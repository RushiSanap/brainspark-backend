# syntax=docker/dockerfile:1
ARG RUBY_VERSION=3.4.13

FROM ruby:${RUBY_VERSION}-slim-bookworm AS base
ENV RAILS_ENV=production \
    BUNDLE_DEPLOYMENT=1 \
    BUNDLE_WITHOUT=development:test
WORKDIR /app
# Runtime libraries: PostgreSQL client, libvips (images), Tesseract (OCR).
RUN apt-get update \
 && apt-get install -y --no-install-recommends libpq5 libvips-dev tesseract-ocr tesseract-ocr-eng \
 && rm -rf /var/lib/apt/lists/*

FROM base AS build
RUN apt-get update \
 && apt-get install -y --no-install-recommends build-essential git libpq-dev libyaml-dev pkg-config \
 && rm -rf /var/lib/apt/lists/*
COPY Gemfile Gemfile.lock ./
RUN bundle install && rm -rf ~/.bundle /usr/local/bundle/cache
COPY . .

FROM base AS final
COPY --from=build /usr/local/bundle /usr/local/bundle
COPY --from=build /app /app
RUN groupadd --system app \
 && useradd --system --gid app --home /app app \
 && mkdir -p /app/tmp /app/log /app/storage \
 && chown -R app:app /app/tmp /app/log /app/storage
USER app
EXPOSE 3000
CMD ["bundle", "exec", "puma", "-C", "config/puma.rb"]
