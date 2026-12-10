# 起動したサーバー自身に実際の構成を書き出させ、測定結果のJSONに残す（scripts/bench.shが使う）。
# 起動時に1回だけ動き、リクエスト処理には関わらない。
if (path = ENV["BENCH_SERVER_INFO"])
  Rails.application.config.after_initialize do
    postgres = ActiveRecord::Base.connection_pool.with_connection { |c| c.select_value("SHOW server_version") }
    # forkの前に接続を閉じ、workerへ引き継がせない
    ActiveRecord::Base.connection_handler.clear_all_connections!

    File.write(path, JSON.pretty_generate(
      ruby: RUBY_DESCRIPTION,
      yjit: defined?(RubyVM::YJIT) ? RubyVM::YJIT.enabled? : false,
      rails: Rails.version,
      rails_env: Rails.env,
      puma: Puma::Const::PUMA_VERSION,
      puma_workers: Integer(ENV.fetch("WEB_CONCURRENCY", 2)),
      puma_threads: Integer(ENV.fetch("RAILS_MAX_THREADS", 5)),
      postgres: postgres,
      log_level: Rails.configuration.log_level.to_s,
      middleware: Rails.application.middleware.map(&:inspect)
    ))
  end
end
