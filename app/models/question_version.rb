class QuestionVersion < ApplicationRecord
  string_enum :display_mode, %w[image text both]
  string_enum :option_mode, %w[in_image separate]

  belongs_to :question, inverse_of: :versions
  belongs_to :created_by, class_name: 'User', optional: true
  has_many :options, -> { order(:position, :label) }, class_name: 'QuestionOption', dependent: :destroy, inverse_of: :question_version

  has_one_attached :question_image   # processed image shown to students
  has_one_attached :original_image   # untouched upload, kept for re-processing
  has_one_attached :solution_image
  has_many_attached :reference_images

  validates :version_number, presence: true
  validates :option_count, numericality: { in: 2..6 }

  # The answer key for this version, in a shape that is easy to evaluate.
  def answer_key
    { correct_options: correct_options.sort, numeric_answer: numeric_answer, numeric_min: numeric_min, numeric_max: numeric_max }
  end

  def option_labels
    ('A'..'F').first(option_count)
  end
end
