require 'open3'
require 'timeout'

module Ocr
  # Runs the Tesseract CLI on an image file. Never raises: returns a Result with status
  # :done, :failed or :unavailable (binary not installed).
  class Extractor < BaseService
    TIMEOUT_SECONDS = 30
    CANDIDATES = %w[/opt/homebrew/bin/tesseract /usr/local/bin/tesseract /usr/bin/tesseract].freeze

    Result = Struct.new(:status, :text, :error, keyword_init: true) do
      def done? = status == :done
    end

    def self.binary
      return ENV['TESSERACT_BIN'] if ENV['TESSERACT_BIN'].present?

      path_dirs = ENV.fetch('PATH', '').split(File::PATH_SEPARATOR)
      found = path_dirs.map { |dir| File.join(dir, 'tesseract') }.find { |f| File.executable?(f) && !File.directory?(f) }
      found || CANDIDATES.find { |f| File.executable?(f) }
    end

    def initialize(image_path:, language: 'eng', timeout: TIMEOUT_SECONDS)
      super()
      @image_path = image_path.to_s
      @language = language
      @timeout = timeout
    end

    def call
      binary = self.class.binary
      return Result.new(status: :unavailable, error: 'Tesseract is not installed.') unless binary

      run(binary)
    rescue Errno::ENOENT, Errno::EACCES
      Result.new(status: :unavailable, error: 'Tesseract could not be started.')
    end

    private

    def run(binary)
      stdout = stderr = ''
      status = nil
      Open3.popen3(binary, @image_path, 'stdout', '-l', @language) do |stdin, out, err, wait|
        stdin.close
        readers = [out, err].map do |io|
          Thread.new do
            Thread.current.report_on_exception = false
            io.read
          end
        end
        begin
          Timeout.timeout(@timeout) do
            stdout, stderr = readers.map(&:value)
            status = wait.value
          end
        rescue Timeout::Error
          kill(wait.pid)
          readers.each(&:kill)
          return Result.new(status: :failed, error: "Tesseract timed out after #{@timeout}s.")
        end
      end
      return Result.new(status: :failed, error: stderr.to_s.strip.first(300)) unless status&.success?

      Result.new(status: :done, text: clean(stdout))
    end

    def kill(pid)
      Process.kill('KILL', pid)
    rescue Errno::ESRCH
      nil
    end

    def clean(text)
      text.to_s.encode('UTF-8', invalid: :replace, undef: :replace).delete("\f").gsub(/[ \t]+\n/, "\n").gsub(/\n{3,}/, "\n\n").strip
    end
  end
end
