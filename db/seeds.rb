# Idempotent seed data for local development.
#   bundle exec rails db:seed
#   SEED_DEMO=1 bundle exec rails db:seed   # also loads the demo question bank and students (see db/seeds/demo.rb)

(1..12).each { |level| Grade.find_or_create_by!(level: level) { |g| g.name = "Class #{level}" } }

['MHT-CET', 'JEE Main', 'JEE Advanced', 'NEET', 'Foundation', 'Board'].each_with_index do |name, i|
  TargetExam.find_or_create_by!(name: name) { |t| t.position = i }
end

admin = User.find_or_initialize_by(username: 'admin')
if admin.new_record?
  admin.assign_attributes(name: 'Administrator', role: 'admin', password: ENV.fetch('SEED_ADMIN_PASSWORD', 'admin123'),
                          email: 'admin@example.com', must_change_password: false)
  admin.save!
  puts 'Created admin user (username: admin).'
end

load Rails.root.join('db/seeds/demo.rb') if ENV['SEED_DEMO'] && File.exist?(Rails.root.join('db/seeds/demo.rb'))
