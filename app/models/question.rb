class Question < ApplicationRecord
  string_enum :nature, %w[objective subjective]
  string_enum :answer_type, %w[single multiple numerical subjective]
  string_enum :difficulty, %w[easy medium hard]
  # `imported` is internal: a row of a template upload waiting for its owner to decide Draft or Ready. It is never listed, counted or
  # offered as a status anywhere (see `listed`).
  string_enum :status, %w[draft ready needs_review archived imported]
  string_enum :ocr_status, %w[pending done failed unavailable]

  belongs_to :subject
  belongs_to :section
  belongs_to :chapter
  belongs_to :topic
  belongs_to :created_by, class_name: 'User', optional: true
  belongs_to :current_version, class_name: 'QuestionVersion', optional: true

  has_many :versions, -> { order(:version_number) }, class_name: 'QuestionVersion', dependent: :destroy, inverse_of: :question
  has_many :question_target_exams, dependent: :destroy
  has_many :target_exams, through: :question_target_exams
  has_many :question_grades, dependent: :destroy
  has_many :grades, through: :question_grades
  has_many :exam_questions, dependent: :restrict_with_error
  has_many :bookmarks, dependent: :destroy

  CODE_PATTERN = /\AQ[A-Z0-9]{5}\z/
  MAX_CODE_ATTEMPTS = 10

  before_validation :generate_code, on: :create, unless: :code
  before_validation :sync_hierarchy_from_topic
  # current_version_id is a foreign key to question_versions: release it before the versions are destroyed.
  before_destroy :detach_current_version, prepend: true
  validate :nature_matches_answer_type
  validates :code, format: { with: CODE_PATTERN }, uniqueness: true
  attr_readonly :code

  # Questions that can go into an online exam.
  scope :usable_in_exams, -> { where(status: 'ready', nature: 'objective').where.not(answer_type: 'subjective') }
  scope :listed, -> { where.not(status: 'imported') }
  # Questions for a class: the ones tagged as suiting it, and untagged ones whose section belongs to it (an untagged question counts
  # for its section's class).
  scope :for_grades, lambda { |grade_ids|
    tagged = QuestionGrade.where(grade_id: grade_ids).select(:question_id)
    untagged = where.not(id: QuestionGrade.select(:question_id)).where(section_id: Section.unscoped.where(grade_id: grade_ids).select(:id))
    where(id: tagged).or(where(id: untagged.select(:id)))
  }
  scope :for_subject, ->(ids) { ids.present? ? where(subject_id: ids) : all }

  def accuracy
    attempt_count.zero? ? nil : (correct_count * 100.0 / attempt_count).round(1)
  end

  def used_in_published_exam?
    exam_questions.joins(:exam).where.not(exams: { status: 'draft' }).exists?
  end

  private

  # "Q" + 5 random letters/digits (e.g. Q7K2XA), unique across questions. Retries on a clash, as Product#generate_master_id does.
  def generate_code
    MAX_CODE_ATTEMPTS.times do
      candidate = "Q#{SecureRandom.alphanumeric(5).upcase}"
      return self.code = candidate unless Question.exists?(code: candidate)
    end
    raise ActiveRecord::RecordNotSaved, "Could not generate a question code after #{MAX_CODE_ATTEMPTS} attempts"
  end

  def detach_current_version
    update_columns(current_version_id: nil) if current_version_id # rubocop:disable Rails/SkipsModelValidations
  end

  def sync_hierarchy_from_topic
    return unless topic

    self.chapter = topic.chapter
    self.section = topic.chapter.section
    self.subject = topic.chapter.section.subject
  end

  def nature_matches_answer_type
    if nature_subjective? && !answer_type_subjective?
      errors.add(:answer_type, 'must be subjective for a subjective question')
    elsif nature_objective? && answer_type_subjective?
      errors.add(:answer_type, 'must be single, multiple or numerical for an objective question')
    end
  end
end
