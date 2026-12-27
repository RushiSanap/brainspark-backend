class User < ApplicationRecord
  has_secure_password

  string_enum :role, %w[admin teacher student]

  has_one :student_profile, dependent: :destroy
  has_many :auth_sessions, dependent: :delete_all
  has_many :teacher_subjects, foreign_key: :teacher_id, dependent: :destroy, inverse_of: :teacher
  has_many :teaching_subjects, through: :teacher_subjects, source: :subject
  has_many :teaching_assignments, foreign_key: :teacher_id, dependent: :destroy, inverse_of: :teacher
  has_many :notifications, dependent: :delete_all
  has_many :device_tokens, dependent: :delete_all
  has_one_attached :photo

  validates :name, :username, presence: true
  validates :username, uniqueness: { case_sensitive: false }, format: { with: /\A[A-Za-z0-9._@-]+\z/, message: 'may only contain letters, numbers and . _ @ -' }
  validates :password, length: { minimum: 6 }, allow_nil: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  scope :active, -> { where(active: true) }
  before_validation { self.also_teaches = false unless admin? }

  scope :staff, -> { where(role: %w[admin teacher]) }
  scope :teaching, -> { where(role: 'teacher').or(where(role: 'admin', also_teaches: true)) }

  def self.find_by_username(username)
    find_by('lower(username) = ?', username.to_s.strip.downcase)
  end

  def locked?
    locked_until.present? && locked_until.future?
  end

  def staff? = admin? || teacher?
  def admin? = role_admin?
  def teacher? = role_teacher?

  # A teacher, or an admin who also teaches (`also_teaches`): who can be given subjects and class assignments.
  def teaches? = teacher? || (admin? && also_teaches)
  def student? = role_student?

  def batch
    student_profile&.batch
  end

  # The batches a teacher works with: the batches of the classes they are assigned to that study the assigned subject
  # (all of them for a whole-class assignment, or just the one batch).
  def teaching_batch_ids
    return [] unless teaches?

    Batch.joins(:batch_subjects)
         .joins('INNER JOIN teaching_assignments ta ON ta.course_id = batches.course_id AND ta.subject_id = batch_subjects.subject_id ' \
                'AND (ta.batch_id IS NULL OR ta.batch_id = batches.id)')
         .where('ta.teacher_id = ?', id).distinct.pluck(:id)
  end

  def teaching_batches
    Batch.where(id: teaching_batch_ids)
  end

  # The batches this user may see in the batch and class lists: nil for an admin (all), the batches they teach otherwise.
  def visible_batch_ids
    admin? ? nil : teaching_batch_ids
  end
end
