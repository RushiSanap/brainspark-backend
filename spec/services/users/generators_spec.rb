require 'rails_helper'

# rubocop:disable RSpec/DescribeClass

RSpec.describe 'Users generators' do
  describe Users::PasswordGenerator do
    it 'builds 8 character passwords with letters and digits and no look-alike characters' do
      200.times do
        password = described_class.call
        expect(password.length).to eq(8)
        expect(password).to match(/[A-Za-z]/).and match(/\d/)
        expect(password).not_to match(/[0O1lI]/)
      end
    end

    it 'is random' do
      expect(Array.new(20) { described_class.call }.uniq.size).to be > 15
    end
  end

  describe Users::UsernameGenerator do
    it 'combines the first name and roll number' do
      expect(described_class.call(name: 'Aarav Sharma', roll: 'R-12')).to eq('aaravr12')
      expect(described_class.call(name: "  Ñandi O'Neil ", roll: nil)).to eq('nandi')
    end

    it 'falls back for names without letters' do
      expect(described_class.call(name: '!!!', roll: '7')).to eq('student7')
    end

    it 'adds a counter until the username is free (case-insensitive, including names already taken in a batch)' do
      create(:user, username: 'Aarav12')
      expect(described_class.call(name: 'Aarav', roll: '12')).to eq('aarav12.2')
      expect(described_class.call(name: 'Aarav', roll: '12', taken: ['AARAV12.2'])).to eq('aarav12.3')
    end
  end
end

# rubocop:enable RSpec/DescribeClass
