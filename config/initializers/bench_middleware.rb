require Rails.root.join("lib/bench/middleware_selector")

# rack-attackとrack-timeoutのRailtieは、自分自身をスタックの別の位置にも追加する。
# config/initializersの時点で読み込めばRailtieの初期化はもう走らないので、
# ここで先頭に挿したものだけがスタックに入る。
Bench::MiddlewareSelector.apply(Rails.application.config.middleware, ENV["MW"])
