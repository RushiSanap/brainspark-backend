require 'rails_helper'

RSpec.describe 'Question codes', type: :request do
  let(:admin) { create(:user, :admin) }
  let!(:question) { create(:question) }

  it 'gives every question a unique code: Q and 5 capital letters or digits' do
    codes = create_list(:question, 5).map(&:code)
    expect(codes).to all(match(/\AQ[A-Z0-9]{5}\z/))
    expect((codes + [question.code]).uniq.size).to eq(6)
  end

  it 'tries again when a generated code is already taken' do
    allow(SecureRandom).to receive(:alphanumeric).with(5).and_return(question.code.delete_prefix('Q'), 'ZZZZ9')
    expect(create(:question).code).to eq('QZZZZ9')
  end

  it 'gives up after ten clashes' do
    allow(SecureRandom).to receive(:alphanumeric).with(5).and_return(question.code.delete_prefix('Q'))
    expect { create(:question) }.to raise_error(ActiveRecord::RecordNotSaved, /question code/)
  end

  it 'never changes' do
    expect { question.update!(code: 'QAAAAA') }.to raise_error(ActiveRecord::ReadonlyAttributeError)
  end

  it 'is in the list rows and found by the search box, in any letter case' do
    get '/api/v1/questions', params: { q: question.code.downcase }, headers: auth_headers(admin)
    expect(json[:data].pluck(:id)).to eq([question.id])
    expect(json[:data].first[:code]).to eq(question.code)
  end

  it 'is not copied: a duplicate gets its own code' do
    copy = Questions::Duplicate.call(question: question, user: admin)
    expect(copy.code).not_to eq(question.code)
  end
end
