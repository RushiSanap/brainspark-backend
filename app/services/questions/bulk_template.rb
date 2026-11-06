require 'csv'

module Questions
  # The CSV template staff download, fill in and upload (with a ZIP of the images it names) to /questions/bulk_import.
  module BulkTemplate
    OPTIONS = %w[option_a option_b option_c option_d option_e option_f].freeze
    HEADERS = (%w[subject class section chapter topic question_text image_file answer_type] + OPTIONS +
               %w[correct_answer difficulty target_exams source year tags solution_text]).freeze
    SAMPLE_ROWS = [
      ['Biology', 'Class 11', 'Botany', 'Plant kingdom', 'Algae', 'Which of the following is an alga?', 'q1.png', 'single',
       'Agaricus', 'Gelidium', 'Funaria', 'Pinus', '', '', 'B', 'medium', 'NEET', 'NEET 2023', '2023', 'pyq, algae',
       'Gelidium yields agar.'],
      ['Physics', 'Class 11', 'Mechanics', 'Laws of motion', 'Newton second law',
       'A 2 kg body is pushed with 10 N. Its acceleration in m/s^2 is?', '', 'numerical', '', '', '', '', '', '', '5', 'easy', 'JEE Main',
       '', '', '', '']
    ].freeze

    def self.csv
      CSV.generate { |csv| [HEADERS, *SAMPLE_ROWS].each { |row| csv << row } }
    end
  end
end
