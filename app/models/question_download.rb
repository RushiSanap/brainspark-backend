# A request to download questions as a spreadsheet + images ZIP (kind `template`, the upload template format) or as a PDF (kind `pdf`, as
# students see them). The file is made in the background, then kept for KEEP_FOR so its owner can download it again.
class QuestionDownload < ApplicationRecord
  KEEP_FOR = 30.days
  MAX_QUESTIONS = 500

  string_enum :kind, %w[template pdf]
  string_enum :status, %w[preparing ready failed expired]

  belongs_to :user
  has_one_attached :file

  scope :visible_to, ->(user) { user.admin? ? all : where(user_id: user.id) }
  scope :lapsed, -> { where(status: 'ready').where(expires_at: ..Time.current) }

  # The page filters this download was made from (kept so "Try again" and "Create again" make the same file).
  def search_params = filters.with_indifferent_access
end
