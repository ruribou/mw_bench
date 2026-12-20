module Bench
  # 環境変数MWの値を、スタックの先頭に挿すミドルウェアの並びに変換する。
  # gemは選ばれたものだけをrequireし、MW=noneのプロセスには何も読み込ませない。
  module MiddlewareSelector
    HIGH_LIMIT = 1_000_000_000
    LONG_TIMEOUT_SECONDS = 60

    BUILDERS = {
      "passthrough" => -> {
        require_relative "passthrough"
        [ Bench::Passthrough ]
      },
      # 1層の差は試行ごとのばらつきに埋もれやすいので、10層重ねて見えるようにする
      "passthrough10" => -> {
        require_relative "passthrough"
        [ Bench::Passthrough, nil, 10 ]
      },
      "deflater" => -> { [ Rack::Deflater ] },
      "attack" => -> {
        require "rack/attack"
        # カウンタはプロセス内メモリに置き、外部I/Oを測定に混ぜない
        Rack::Attack.cache.store = ActiveSupport::Cache::MemoryStore.new
        Rack::Attack.throttle("req/ip", limit: HIGH_LIMIT, period: 60) { |request| request.ip }
        [ Rack::Attack ]
      },
      "cors" => -> {
        require "rack/cors"
        rules = proc do
          allow do
            origins "*"
            resource "*", headers: :any, methods: %i[get post options]
          end
        end
        [ Rack::Cors, rules ]
      },
      "timeout" => -> {
        require "rack/timeout/base"
        # 既定ではリクエストごとに状態遷移ログの処理が走るため、タイムアウト処理だけを残す
        Rack::Timeout::Logger.disable
        [ Rack::Timeout, { service_timeout: LONG_TIMEOUT_SECONDS } ]
      }
    }.freeze

    module_function

    def names(value)
      names = value.to_s.split(",").map(&:strip).reject(&:empty?)
      return [] if names.empty? || names == [ "none" ]

      unknown = names - BUILDERS.keys
      if unknown.any?
        raise ArgumentError, "MW=#{value} は不正です（不明な値: #{unknown.join(", ")}）。" \
          "none を単独で指定するか、#{BUILDERS.keys.join(", ")} をカンマ区切りで指定してください"
      end
      raise ArgumentError, "MW=#{value} は不正です（同じミドルウェアが重複しています）" if names.uniq != names

      names
    end

    # MWに書いた順がそのまま外側からの順になるよう、逆順に先頭へ挿す。
    def apply(middleware, value)
      names(value).reverse_each do |name|
        klass, options, layers = BUILDERS.fetch(name).call
        (layers || 1).times do
          case options
          when Proc then middleware.insert_before(0, klass, &options)
          when Hash then middleware.insert_before(0, klass, **options)
          else middleware.insert_before(0, klass)
          end
        end
      end
    end
  end
end
