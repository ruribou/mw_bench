# アプリは常にforkの前に読み込まれる（Pumaのpreload_app!と同じ）
worker_processes Integer(ENV.fetch("WEB_CONCURRENCY", 10))

listen "127.0.0.1:#{ENV.fetch("PORT", 3000)}"
