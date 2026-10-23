# When DOC_EXAMPLES=1, request specs tagged `doc: 'key'` save their real response to tmp/api_examples/<key>.json.
# docs/api/*.md examples are copied from these files, so they match real output.
RSpec.configure do |config|
  config.after(:each, :doc, type: :request) do |example|
    next unless ENV['DOC_EXAMPLES']

    dir = Rails.root.join('tmp/api_examples')
    FileUtils.mkdir_p(dir)
    body = response.body.to_s
    parsed = begin
      JSON.parse(body)
    rescue JSON::ParserError
      body[0, 600]
    end
    File.write(dir.join("#{example.metadata[:doc]}.json"),
               JSON.pretty_generate(status: response.status, request: { method: request.method, path: request.fullpath }, body: parsed))
  end
end
