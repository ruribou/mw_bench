# syntax=docker/dockerfile:1
# 測定用の実行環境。Puma と oha をここで動かし、PostgreSQL は compose.yml の db に任せる。
# ホストの Ruby や oha のバージョンに左右されないよう、どちらもここで固定する。
FROM ruby:4.0.10-slim

ARG TARGETARCH
ARG OHA_VERSION=1.16.0
ARG OHA_SHA256_ARM64=99a790eb8c3e0feaca974bd6b32f0f8d4426a0c5b289f39e833e5b2c7529cd39
ARG OHA_SHA256_AMD64=620bb9e16fb53eabc9a3fc45f88bdb41fefa3fee5c05e75892011ce320391716

RUN apt-get update -qq && \
    apt-get install --no-install-recommends -y build-essential ca-certificates curl libpq-dev libyaml-dev && \
    rm -rf /var/lib/apt/lists/*

RUN case "$TARGETARCH" in \
      arm64) sha256=$OHA_SHA256_ARM64 ;; \
      amd64) sha256=$OHA_SHA256_AMD64 ;; \
      *) echo "未対応のアーキテクチャです: $TARGETARCH" >&2; exit 1 ;; \
    esac && \
    curl -fsSL -o /usr/local/bin/oha "https://github.com/hatoo/oha/releases/download/v${OHA_VERSION}/oha-linux-${TARGETARCH}" && \
    echo "$sha256  /usr/local/bin/oha" | sha256sum -c - && \
    chmod +x /usr/local/bin/oha

ENV RAILS_ENV=production \
    BUNDLE_WITHOUT=development

WORKDIR /app

COPY Gemfile Gemfile.lock .ruby-version ./
RUN bundle install

COPY . .
RUN mkdir -p tmp log results

CMD ["scripts/bench.sh"]
