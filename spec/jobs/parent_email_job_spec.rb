require 'rails_helper'

RSpec.describe ParentEmailJob do
  let(:student) { create(:student_user, name: 'Meera Joshi') }

  before { student.student_profile.update!(parent_email: 'anil@example.com', parent_name: 'Anil Joshi') }

  it "emails the student's parent" do
    expect { described_class.perform_now(student.id, 'result_published', 'Result published', 'Meera scored 82%') }
      .to change { ActionMailer::Base.deliveries.size }.by(1)
    mail = ActionMailer::Base.deliveries.last
    expect(mail.to).to eq(['anil@example.com'])
    expect(mail.subject).to eq('[BrainSpark] Result published - Meera Joshi')
    expect(mail.text_part.body.to_s).to include('Dear Anil Joshi', 'Meera Joshi', 'Meera scored 82%')
    expect(mail.html_part.body.to_s).to include('Meera scored 82%')
  end

  it 'does nothing without a parent email, for non-students or unknown ids' do
    student.student_profile.update!(parent_email: nil)
    expect { described_class.perform_now(student.id, 'k', 'T', 'B') }.not_to(change { ActionMailer::Base.deliveries.size })
    teacher = create(:teacher_user)
    expect { described_class.perform_now(teacher.id, 'k', 'T', 'B') }.not_to(change { ActionMailer::Base.deliveries.size })
    expect { described_class.perform_now(0, 'k', 'T', 'B') }.not_to raise_error
  end
end
