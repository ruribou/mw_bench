require "falcon/environment/rack"

# serviceブロックの中では未定義のメソッドがすべて設定項目として扱われるため、外で計算しておく
app_root = File.expand_path("..", __dir__)
worker_count = Integer(ENV.fetch("WEB_CONCURRENCY", 2))
url = "http://127.0.0.1:#{ENV.fetch("PORT", 3000)}"

service "mw_bench" do
  include Falcon::Environment::Rack

  root app_root

  # Pumaのpreload_app!と同じく、forkの前にRailsを読み込む
  preload [ File.join(app_root, "config/environment.rb") ]

  count worker_count

  endpoint { Async::HTTP::Endpoint.parse(url).with(protocol: Async::HTTP::Protocol::HTTP11) }

  # scripts/bench.shが全workerの起動を待つための目印
  prepare_worker! do |*|
    $stdout.puts "falcon worker ready"
    $stdout.flush
  end
end
