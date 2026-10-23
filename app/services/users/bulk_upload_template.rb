require 'csv'

module Users
  # The CSV template admins download, fill in and upload to /users/bulk_upload.
  # batch_type and batch can stay empty for classes without batches (batch_type only matters when a class has batch types).
  class BulkUploadTemplate
    HEADERS = %w[name username password roll_number location class batch_type batch parent_name parent_mobile parent_email
                 email mobile extra_time_percent].freeze
    SAMPLE = ['Aarav Sharma', '', '', '12', 'Pune', 'Class 11', 'Regular', 'PCM', 'Rakesh Sharma', '9876543210',
              'rakesh@example.com', 'aarav@example.com', '9123456789', '0'].freeze

    def self.csv
      CSV.generate { |csv| [HEADERS, SAMPLE].each { |row| csv << row } }
    end
  end
end
