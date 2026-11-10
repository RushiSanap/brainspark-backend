module Questions
  # Starts a download of the questions a page shows: checks how many there are, records the request with a readable summary of its
  # filters, and queues the file to be made. Returns the QuestionDownload (status `preparing`).
  class DownloadRequest < BaseService
    FILTER_KEYS = %w[subject_id subject_ids section_id chapter_id topic_id target_exam_ids difficulty answer_type status include_archived
                     nature grade_id source year tag created_by_id created_from created_to used last_used_before accuracy_min accuracy_max
                     q usable_in_exams sort dir].freeze
    STATUS_LABELS = { 'draft' => 'Drafted', 'ready' => 'Ready', 'needs_review' => 'Needs review', 'archived' => 'Archived' }.freeze

    def initialize(user:, kind:, filters:, include_answer_key: true)
      super()
      @user = user
      @kind = kind.to_s
      @filters = clean(filters)
      @include_answer_key = include_answer_key
    end

    def call
      raise UnprocessableError, 'kind must be template or pdf.' unless QuestionDownload.kinds.key?(@kind)

      search = Questions::Search.new(@filters, user: @user)
      count = search.filtered.count
      raise UnprocessableError, 'There are no questions to download with these filters.' if count.zero?
      if count > QuestionDownload::MAX_QUESTIONS
        raise UnprocessableError,
              "Download at most #{QuestionDownload::MAX_QUESTIONS} questions at a time: #{count} match. Narrow the filters first."
      end

      download = QuestionDownload.create!(user: @user, kind: @kind, status: 'preparing', question_count: count, filters: @filters,
                                          summary: summary(search), include_answer_key: @kind == 'pdf' && @include_answer_key)
      QuestionDownloadJob.perform_later(download.id)
      download
    end

    private

    def clean(filters)
      raw = filters.respond_to?(:to_unsafe_h) ? filters.to_unsafe_h : filters.to_h
      raw.stringify_keys.slice(*FILTER_KEYS).compact_blank
    end

    # "Ready · Physics · Class 11": the tab, the deepest subject/section/chapter/topic chosen, the class, and how many other filters.
    def summary(search)
      parts = [status_text, taxonomy_text(search), grade_text].compact_blank
      others = (@filters.keys - %w[status subject_id subject_ids section_id chapter_id topic_id grade_id sort dir include_archived]).size
      parts << "#{others} other #{'filter'.pluralize(others)}" if others.positive?
      parts.join(' · ')
    end

    def status_text
      statuses = Array(@filters['status']).flat_map { |s| s.to_s.split(',') }
      statuses.empty? ? 'All' : statuses.map { |s| STATUS_LABELS.fetch(s, s.humanize) }.join(', ')
    end

    def taxonomy_text(search)
      level = %i[topic chapter section subject].find { |l| search.taxonomy_ids(l).any? }
      return 'every subject' unless level

      model = { topic: Topic, chapter: Chapter, section: Section, subject: Subject }.fetch(level)
      model.unscoped.where(id: search.taxonomy_ids(level)).pluck(:name).join(', ')
    end

    def grade_text
      @filters['grade_id'].present? ? Grade.where(id: @filters['grade_id']).pick(:name) : nil
    end
  end
end
