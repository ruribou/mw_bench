environment ENV.fetch("RAILS_ENV", "production")

workers Integer(ENV.fetch("WEB_CONCURRENCY", 2))

# 最小と最大を揃え、測定中にスレッド数が変わらないようにする
threads_count = Integer(ENV.fetch("RAILS_MAX_THREADS", 5))
threads threads_count, threads_count

preload_app!

bind "tcp://127.0.0.1:#{ENV.fetch("PORT", 3000)}"
