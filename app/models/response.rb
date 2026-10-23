class Response < ApplicationRecord
  string_enum :status, %w[not_visited not_answered answered marked answered_marked]
  string_enum :outcome, %w[correct wrong partial unattempted dropped], validate: false

  belongs_to :attempt
  belongs_to :exam_question

  def answered_value?
    selected_options.present? || !numeric_value.nil?
  end
end
