# brainspark-backend

JSON API for the BrainSpark online exam platform (Rails 8 API + PostgreSQL).

- Requirements: `../docs/brainspark-requirements.html`
- Architecture and conventions: `docs/ARCHITECTURE.md`
- API reference (by area): `docs/api/*.md`

## Stack (aligned with the `catalog` reference repo)
Ruby 3.4 · Rails 8.1 (API) · PostgreSQL · versioned REST under `/api/v1` · service objects (`BaseService.call`) · `ExceptionHandler` concern for JSON errors · Pagy · CanCanCan · RSpec + FactoryBot + Shoulda · RuboCop · Brakeman · Sidekiq (production) with sidekiq-cron.
Not carried over from the reference: Pattern-internal gems and auth (Auth0, `secure-api`, Sidekiq Pro/Ent, Datadog). BrainSpark uses its own username/password login with server-side sessions.

## Run
```bash
export RBENV_VERSION=3.4.6          # or use your Ruby 3.4 manager
bundle install
bin/rails db:create db:migrate db:seed          # admin / admin123
SEED_DEMO=1 bin/rails db:seed                    # demo centre, students, ~150 questions
bin/rails server -p 3000                          # http://localhost:3000
bundle exec rspec
```
System tools used: libvips (image processing) and Tesseract (OCR). OCR degrades gracefully when Tesseract is missing.
Redis is only needed in production (Sidekiq). In development jobs run in-process.
