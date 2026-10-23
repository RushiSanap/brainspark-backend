module Users
  # Random, easy-to-read passwords for hand-out sheets (no 0/O, 1/l/I). Always contains a letter and a digit.
  class PasswordGenerator
    LETTERS = %w[a b c d e f g h j k m n p q r s t u v w x y z A B C D E F G H J K L M N P Q R S T U V W X Y Z].freeze
    DIGITS = %w[2 3 4 5 6 7 8 9].freeze
    ALPHABET = (LETTERS + DIGITS).freeze

    def self.call(length = 8)
      chars = Array.new(length) { ALPHABET.sample(random: SecureRandom) }
      digit_at, letter_at = (0...length).to_a.sample(2, random: SecureRandom)
      chars[digit_at] = DIGITS.sample(random: SecureRandom)
      chars[letter_at] = LETTERS.sample(random: SecureRandom)
      chars.join
    end
  end
end
