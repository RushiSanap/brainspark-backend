class Exam < ApplicationRecord
  string_enum :status, %w[draft published cancelled]
  string_enum :category, %w[full_mock subject_test chapter_test topic_test custom]
  string_enum :selection_mode, %w[manual random hybrid]
  string_enum :multiple_scheme, %w[all_or_nothing partial]
  string_enum :navigation, %w[free sequential]
  string_enum :early_submit, %w[allowed not_allowed after_minutes]
  string_enum :part_switching, %w[free fixed]
  string_enum :timer_mode, %w[continuous pause]
  string_enum :calculator, %w[none basic scientific]
  string_enum :result_publish_mode, %w[immediate scheduled manual]
  string_enum :result_visibility, %w[own own_rank full_list]

  belongs_to :creator, class_name: 'User'
  belongs_to :target_exam, optional: true
  has_many :parts, -> { order(:position, :id) }, class_name: 'ExamPart', dependent: :destroy, inverse_of: :exam
  has_many :exam_questions, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :exam
  has_many :selection_rules, -> { order(:position, :id) }, dependent: :destroy, inverse_of: :exam
  has_many :assignments, class_name: 'ExamAssignment', dependent: :destroy
  has_many :exam_students, dependent: :destroy
  has_many :students, through: :exam_students
  has_many :attempts, dependent: :restrict_with_error
  has_many :results, dependent: :restrict_with_error

  validates :title, presence: true
  validates :duration_minutes, numericality: { greater_than: 0 }
  validates :marks_per_question, :negative_marks, numericality: { greater_than_or_equal_to: 0 }
  validate :schedule_is_consistent, if: -> { window_start_at.present? }

  scope :upcoming_or_live, -> { where(status: 'published').where('hard_end_at > ?', Time.current) }
  # SQL twin of #phase (draft | upcoming | open | closed | cancelled).
  scope :in_phase, lambda { |phase, now = Time.current|
    case phase.to_s
    when 'draft' then where(status: 'draft')
    when 'cancelled' then where(status: 'cancelled')
    when 'upcoming' then where(status: 'published').where('window_start_at > ?', now)
    when 'open' then where(status: 'published').where('window_start_at <= ? AND hard_end_at >= ?', now, now)
    when 'closed' then where(status: 'published').where(hard_end_at: ...now)
    else all
    end
  }

  # draft | upcoming | open | closed | cancelled -- derived from status and the clock.
  def phase(now = Time.current)
    return 'cancelled' if cancelled?
    return 'draft' if draft? || window_start_at.nil?
    return 'upcoming' if now < window_start_at
    return 'open' if now <= hard_end_at

    'closed'
  end

  def results_published?
    results_published_at.present? && results_published_at <= Time.current
  end

  def scheduled?
    published? && window_start_at.present?
  end

  private

  def schedule_is_consistent # rubocop:disable Metrics/CyclomaticComplexity
    return if hard_end_at.nil? || hard_login_at.nil?

    errors.add(:hard_login_at, 'must be after the window start') if hard_login_at <= window_start_at
    errors.add(:hard_end_at, 'must not be before the hard login time') if hard_end_at < hard_login_at
    if hard_end_at < window_start_at + duration_minutes.minutes
      errors.add(:hard_end_at,
                 'must allow at least the full duration after the window start')
    end
    errors.add(:window_end_at, 'must be after the window start') if window_end_at && window_end_at <= window_start_at
  end
end
