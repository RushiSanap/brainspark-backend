source 'https://rubygems.org'

ruby '~> 3.4'

gem 'rails', '~> 8.1.4'
gem 'pg', '~> 1.1'
gem 'puma', '>= 5.0'
gem 'bootsnap', require: false
gem 'tzinfo-data', platforms: %i[windows jruby]

# API
gem 'bcrypt', '~> 3.1'
gem 'cancancan'
gem 'pagy', '~> 9.0'
gem 'rack-cors'
gem 'rack-attack'

# Files, images, documents
gem 'image_processing', '~> 1.2'
gem 'prawn'
gem 'prawn-table'
gem 'caxlsx'
gem 'roo'
gem 'csv'
gem 'matrix'

# Background jobs
gem 'sidekiq', '~> 8.0'
gem 'sidekiq-cron'

group :development, :test do
  gem 'debug', platforms: %i[mri windows], require: 'debug/prelude'
  gem 'brakeman', require: false
  gem 'bundler-audit', require: false
  gem 'dotenv-rails'
  gem 'factory_bot_rails'
  gem 'rspec-rails', '~> 7.0'
  gem 'shoulda-matchers'
  gem 'simplecov', require: false
  gem 'rubocop', require: false
  gem 'rubocop-rails', require: false
  gem 'rubocop-rspec', require: false
  gem 'rubocop-performance', require: false
end

group :development do
  gem 'listen'
end
