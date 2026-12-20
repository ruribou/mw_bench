require_relative "boot"

require "rails"
# 使うフレームワークだけを読み込む
require "active_model/railtie"
require "active_record/railtie"
require "action_controller/railtie"

Bundler.require(*Rails.groups)

module MwBench
  class Application < Rails::Application
    config.load_defaults 8.1

    config.api_only = true

    # load_defaults 7.2以降はRailsがproductionでYJITを自動的に有効化する。
    # それを止め、YJITの有無がRUBY_YJIT_ENABLEだけで決まるようにする。
    config.yjit = false

    # Falconは1つのthreadで複数のリクエストをFiberとして処理する。
    # DB接続などの状態をリクエストごとに分けるため、Falconのときだけfiber単位にする。
    config.active_support.isolation_level = :fiber if ENV["SERVER"] == "falcon"

    # 秘密情報を扱わないローカル専用アプリなので、master.keyなしで起動できるよう固定値を使う。
    config.secret_key_base = "mw-bench-local-only-" + "0" * 64

    # RAILS_ENV=productionのままdb:setupを繰り返せるようにする（ローカル専用）。
    config.active_record.protected_environments = []
  end
end
