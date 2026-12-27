require 'rails_helper'

RSpec.describe Push::FcmClient do
  let(:credentials) do
    { 'project_id' => 'brainspark-test', 'client_email' => 'sender@example.iam.gserviceaccount.com', 'private_key' => 'unused' }
  end
  let(:client) { described_class.new(credentials: credentials) }

  # A real Net::HTTP response object for the given status code and body.
  def response(code, body = '{}')
    klass = Net::HTTPResponse::CODE_TO_OBJ.fetch(code.to_s)
    klass.new('1.1', code.to_s, 'status').tap { |r| allow(r).to receive(:body).and_return(body) }
  end

  before { allow(client).to receive(:access_token).and_return('token') }

  it 'reports :sent when FCM accepts the message' do
    allow(client).to receive(:post_message).and_return(response(200))
    expect(client.send_to('device-token', title: 'Exam soon', body: 'Starts in 1 hour')).to eq(:sent)
  end

  it 'reports :unregistered when the device token is no longer valid' do
    body = '{"error":{"status":"NOT_FOUND","details":[{"errorCode":"UNREGISTERED"}]}}'
    allow(client).to receive(:post_message).and_return(response(404, body))
    expect(client.send_to('old-token', title: 't', body: 'b')).to eq(:unregistered)
  end

  it 'raises on other failures' do
    allow(client).to receive(:post_message).and_return(response(500, 'boom'))
    expect { client.send_to('token', title: 't', body: 'b') }.to raise_error(Push::FcmClient::Error, /500/)
  end

  it 'sends the data payload as strings' do
    sent_body = nil
    fake_http = instance_double(Net::HTTP)
    allow(fake_http).to receive(:request) do |req|
      sent_body = JSON.parse(req.body)
      response(200)
    end
    allow(Net::HTTP).to receive(:start).and_yield(fake_http)
    client.send_to('token', title: 't', body: 'b', data: { 'exam_id' => 7 })
    expect(sent_body.dig('message', 'data')).to eq('exam_id' => '7')
    expect(sent_body.dig('message', 'token')).to eq('token')
  end

  it 'includes the image only when one is given' do
    bodies = []
    fake_http = instance_double(Net::HTTP)
    allow(fake_http).to receive(:request) do |req|
      bodies << JSON.parse(req.body)
      response(200)
    end
    allow(Net::HTTP).to receive(:start).and_yield(fake_http)
    client.send_to('token', title: 't', body: 'b', image_url: 'https://example.com/banner.png')
    client.send_to('token', title: 't', body: 'b')
    expect(bodies.first.dig('message', 'notification', 'image')).to eq('https://example.com/banner.png')
    expect(bodies.last.dig('message', 'notification')).to eq('title' => 't', 'body' => 'b')
  end

  it 'signs the service account assertion with RS256 so Google can verify it' do
    key = OpenSSL::PKey::RSA.new(2048)
    signed = described_class.new(credentials: credentials.merge('private_key' => key.to_pem))
    jwt = signed.send(:signed_jwt, { iss: 'sender', aud: 'x' })
    header, payload, signature = jwt.split('.')
    decoded = Base64.urlsafe_decode64(payload)
    expect(JSON.parse(Base64.urlsafe_decode64(header))).to eq('alg' => 'RS256', 'typ' => 'JWT')
    expect(JSON.parse(decoded)).to eq('iss' => 'sender', 'aud' => 'x')
    expect(key.public_key.verify(OpenSSL::Digest.new('SHA256'), Base64.urlsafe_decode64(signature), "#{header}.#{payload}")).to be(true)
  end
end
