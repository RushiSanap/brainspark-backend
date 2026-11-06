# A bulk upload of questions: by spreadsheet template (the sheet and the ZIP of images are kept) or by screenshots.
# Its questions carry the hidden tag "batch:<token>".
class QuestionUpload < ApplicationRecord
  string_enum :kind, %w[template screenshots]

  belongs_to :user
  has_one_attached :sheet
  has_one_attached :images_zip

  scope :recent, -> { where(created_at: 7.days.ago..) }
  scope :visible_to, ->(user) { user.admin? ? all : where(user_id: user.id) }

  validates :token, presence: true, uniqueness: true

  def batch_tag = "#{Questions::Input::BATCH_PREFIX}#{token}"

  # Questions of this upload.
  def questions = Question.where('? = ANY (questions.tags)', batch_tag)

  # Imported questions the person has not decided on yet (template uploads) or drafts still to finish (screenshot uploads).
  def awaiting_count
    questions.where(status: kind_template? ? 'imported' : 'draft').count
  end
end
