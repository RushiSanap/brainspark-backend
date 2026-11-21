require 'rails_helper'

RSpec.describe Analytics::Filters do
  describe 'ids' do
    it 'takes whole numbers, as a value, a list or a comma separated string' do
      expect(described_class.new(grade_id: '3').grade_ids).to eq([3])
      expect(described_class.new(batch_id: %w[1 2]).batch_ids).to eq([1, 2])
      expect(described_class.new(location_id: '4, 5').location_ids).to eq([4, 5])
    end

    it 'refuses anything that is not a whole number with a 422 (UnprocessableError)' do
      expect { described_class.new(batch_id: 'abc') }.to raise_error(UnprocessableError, /batch_id must be whole numbers/)
      expect { described_class.new(grade_id: '1,x') }.to raise_error(UnprocessableError, /grade_id/)
      expect { described_class.new(location_id: '1.5') }.to raise_error(UnprocessableError, /location_id/)
      expect { described_class.new(location_id: '-1') }.to raise_error(UnprocessableError, /location_id/)
    end

    it 'refuses nested params such as location_id[x]=1' do
      nested = ActionController::Parameters.new(location_id: { x: '1' })
      expect { described_class.from_params(nested) }.to raise_error(UnprocessableError, /location_id must be a value or a list/)
      expect { described_class.new(grade_id: { '0' => '1' }) }.to raise_error(UnprocessableError, /grade_id/)
      expect { described_class.new(batch_type: [{ x: 'regular' }]) }.to raise_error(UnprocessableError, /batch_type/)
    end

    it 'still refuses a bad batch type' do
      expect { described_class.new(batch_type: 'Not Valid') }.to raise_error(UnprocessableError, 'batch_type is not valid')
    end
  end
end
