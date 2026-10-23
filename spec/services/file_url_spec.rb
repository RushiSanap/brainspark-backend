require 'rails_helper'
RSpec.describe FileUrl do
  it 'handles attachments from has_many_attached' do
    q = create(:question)
    v = q.current_version || q.versions.first
    v.reference_images.attach(io: StringIO.new(File.binread(Rails.root.join('spec/support/question_helpers.rb'))), filename: 'a.png', content_type: 'image/png')
    expect(v.reference_images.map { |i| FileUrl.for(i) }.first).to include('/rails/active_storage/disk/')
  end
end
