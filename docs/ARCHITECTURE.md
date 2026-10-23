# BrainSpark backend – architecture and conventions

Rails 8.1 API (Ruby 3.4), PostgreSQL, ActiveStorage (local disk in dev), Sidekiq (prod) / async (dev), CanCanCan, Pagy.
Product requirements: `../../docs/brainspark-requirements.html` (repo root `docs/`). Read the sections for your area.

## Layout
- `app/controllers/api/v1/**` – thin controllers. Authenticate via `ApplicationController` (Bearer token).
- `app/services/<area>/**` – business logic, one class per operation, `class X < BaseService; def call`. Called as `X.call(...)`.
- `app/serializers/**` – `BaseSerializer` subclasses with `#as_json` returning a Hash.
- `app/jobs/**` – ActiveJob classes.
- `config/routes/<area>.rb` – each area owns ONE route file (drawn inside `namespace :api / :v1`). Edit only your own.
- `spec/**` – RSpec. Factories in `spec/factories/<area>.rb`.
- `docs/api/<area>.md` – API reference for the frontend (see "API docs" below).

## Roles
`User#role` is `admin | teacher | student` (`user.admin?`, `user.teacher?`, `user.student?`, `user.staff?`).
Use `require_admin!`, `require_staff!`, `require_student!` in controllers. Use `authorize!`/`can?` (CanCanCan, `Ability`) where useful.
Teachers see the whole question bank but may create/edit questions and exams only for their `teacher_subjects` and (for assignment) `teacher_batches`. Enforce this in services.
All permission checks are server side.

## JSON conventions (the frontend relies on these exactly)
- Success, single: `{ "data": {...} }`. List: `{ "data": [...], "meta": { "page", "per_page", "total", "pages" } }` (use `render_page`).
- Non-paginated list: `{ "data": [...] }`.
- Error: `{ "errors": ["message", ...] }` with 401/403/404/409/422 (see `ExceptionHandler`). Exam rule violations add `"code"`.
- Keys are `snake_case`. IDs are integers. Times are ISO-8601 strings with offset (`time.iso8601`).
- **Decimals (marks, scores, percentages) are JSON numbers, never strings**: call `.to_f`.
- Pagination query params: `page`, `per_page` (max 200). Sorting: `sort` (field) and `dir` (`asc|desc`) where relevant.
- Booleans are real booleans. Missing values are `null`.
- File URLs come from `FileUrl.for(attachment, expires_in:)` (short-lived signed URLs). Never expose permanent links or blob signed ids.
- Mutations by staff should call `audit!('area.action', record, changeset: {...})`.

## Enums
Use `string_enum` (see `ApplicationRecord`). Values are prefixed with the attribute name except `status`:
`exam.status` -> `exam.draft?`; `exam.navigation` -> `exam.navigation_free?`; `Question.nature_objective` scope.

## Time and authority
- Server time is the only time. Students never send timestamps that the server trusts.
- Time zone is Asia/Kolkata for display; DB stores UTC.

## Testing
- Each agent uses its own test DB: `export TEST_ENV_NUMBER=<n>` then `RAILS_ENV=test bundle exec rails db:create db:schema:load`.
- Run `bundle exec rspec spec/<your paths>`; keep specs fast. Request specs use `auth_headers(user)` and `json` helpers (`spec/support/auth_helpers.rb`).
- Run `bundle exec rubocop <your files>`; fix offences in files you wrote.

## Schema
Tables already exist for every feature (see `db/schema.rb` and `db/migrate`). Do not edit existing migrations.
If you truly need a new column/table, add a NEW migration with a unique timestamp prefix for your area (`2026<AREA>...`), keep it additive, then run `bundle exec rails db:migrate` and `RAILS_ENV=test TEST_ENV_NUMBER=<n> bundle exec rails db:schema:load`. Mention it in your report.
Do not modify `Gemfile`. Needed tools already installed: `prawn`, `prawn-table`, `caxlsx`, `roo`, `csv`, `image_processing` (vips), Tesseract CLI (call via `Open3`).

## API docs
For every endpoint write to `docs/api/<area>.md`: method + path, who may call it, query/body params, and an example JSON response (copied from a real spec run, not invented). The frontend is built from these docs.
