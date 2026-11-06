module Questions
  # Turns many screenshots into DRAFT questions that share default tags. All files are checked first: if any is not a
  # valid image nothing is created, so "sequence N" in an answer-key sheet always means "Nth file of the request".
  #
  # The batch token is stored as a hidden "batch:<token>" tag (no schema change). It is not listed in `tags`;
  # serializers expose it as `upload_batch`.
  class BulkUpload < BaseService
    MAX_FILES = 200
    Result = Struct.new(:upload_batch, :created, keyword_init: true)

    def initialize(user:, files:, defaults:)
      super()
      @user = user
      @files = Array(files).select { |f| Questions::Upload.upload?(f) }
      @defaults = Questions::Input.new(defaults).attrs.except(:question_image, :reference_images, :solution_image, :status, :options)
    end

    def call
      raise UnprocessableError, 'Choose at least one image file (files[]).' if @files.empty?
      raise UnprocessableError, "Upload at most #{MAX_FILES} files at a time." if @files.size > MAX_FILES
      raise UnprocessableError, 'topic_id is required: choose the topic these questions belong to.' if @defaults[:topic_id].blank?
      raise UnprocessableError, 'Topic not found.' unless Topic.exists?(@defaults[:topic_id])

      uploads = wrap_all
      token = SecureRandom.alphanumeric(10).downcase
      created = uploads.each_with_index.map do |upload, index|
        question = Questions::Create.call(user: @user, attrs: @defaults.merge(question_image: upload, status: 'draft'),
                                          extra_tags: ["#{Questions::Input::BATCH_PREFIX}#{token}"])
        { id: question.id, filename: upload.filename, sequence: index + 1 }
      end
      QuestionUpload.create!(user: @user, token: token, kind: 'screenshots', total_rows: created.size, created_count: created.size,
                             result: created.map { |c| { sequence: c[:sequence], id: c[:id], filename: c[:filename] } })
      Result.new(upload_batch: token, created: created)
    end

    private

    def wrap_all
      errors = []
      uploads = @files.map do |file|
        Questions::Upload.wrap(file, field: file.respond_to?(:original_filename) ? file.original_filename : 'file')
      rescue UnprocessableError => e
        errors.concat(e.errors)
        nil
      end
      raise UnprocessableError, errors if errors.any?

      uploads
    end
  end
end
