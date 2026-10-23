class User < ApplicationRecord
  has_secure_password

  string_enum :role, %w[admin teacher student]

  has_one :student_profile, dependent: :destroy
  has_many :auth_sessions, dependent: :delete_all
  has_many :teacher_subjects, foreign_key: :teacher_id, dependent: :destroy, inverse_of: :teacher
  has_many :teaching_subjects, through: :teacher_subjects, source: :subject
  has_many :teacher_batches, foreign_key: :teacher_id, dependent: :destroy, inverse_of: :teacher
  has_many :teaching_batches, through: :teacher_batches, source: :batch
  has_many :notifications, dependent: :delete_all
  has_one_attached :photo

  validates :name, :username, presence: true
  validates :username, uniqueness: { case_sensitive: false }, format: { with: /\A[A-Za-z0-9._@-]+\z/, message: 'may only contain letters, numbers and . _ @ -' }
  validates :password, length: { minimum: 6 }, allow_nil: true
  validates :email, format: { with: URI::MailTo::EMAIL_REGEXP }, allow_blank: true

  scope :active, -> { where(active: true) }
  scope :staff, -> { where(role: %w[admin teacher]) }

  def self.find_by_username(username)
    find_by('lower(username) = ?', username.to_s.strip.downcase)
  end

  def locked?
    locked_until.present? && locked_until.future?
  end

  def staff? = admin? || teacher?
  def admin? = role_admin?
  def teacher? = role_teacher?
  def student? = role_student?

  def batch
    student_profile&.batch
  end
end
