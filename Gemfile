source "https://rubygems.org"

ruby file: ".ruby-version"

gem "rails", "~> 8.1.4", ">= 8.1.4.1"
gem "pg", "~> 1.7"
gem "puma", "~> 8.2"
gem "bootsnap", require: false

# 測定対象のミドルウェア。
# rack-attack と rack-timeout は require されるだけで自分自身をスタックに追加しようとするため、
# 自動 require はせず、MW で選ばれたときだけ config/initializers/bench_middleware.rb で読み込む。
gem "rack-attack", "~> 6.8", require: false
gem "rack-cors", "~> 3.0", require: false
gem "rack-timeout", "~> 0.7.0", require: false

group :development do
  gem "rubocop-rails-omakase", require: false
end
