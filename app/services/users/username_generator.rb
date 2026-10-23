module Users
  # Builds a unique username from a name and roll number, e.g. "Aarav Sharma", roll "12" -> "aarav12".
  # Appends a counter when the candidate is taken (case-insensitive, also checks `taken` names given by the caller).
  class UsernameGenerator < BaseService
    def initialize(name:, roll: nil, taken: [])
      super()
      @name = name.to_s
      @roll = roll.to_s
      @taken = taken.map { |u| u.to_s.downcase }
    end

    def call
      base = candidate_base
      candidate = base
      counter = 1
      while taken?(candidate)
        counter += 1
        candidate = "#{base}.#{counter}"
      end
      candidate
    end

    private

    def candidate_base
      first = @name.unicode_normalize(:nfkd).gsub(/\p{Mn}/, '').downcase.scan(/[a-z0-9]+/).first.to_s.first(14)
      first = 'student' if first.blank?
      roll = @roll.downcase.gsub(/[^a-z0-9]/, '').first(10)
      "#{first}#{roll}"
    end

    def taken?(candidate)
      @taken.include?(candidate.downcase) || User.exists?(['lower(username) = ?', candidate.downcase])
    end
  end
end
