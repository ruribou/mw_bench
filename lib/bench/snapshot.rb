module Bench
  # シード直後のDBをPostgreSQLのテンプレートDBとして保存し、そこから複製して初期状態に戻す。
  # DELETEやUPDATEで戻す方法と違い、行・シーケンス・インデックスの物理状態まで毎回同じになる。
  module Snapshot
    module_function

    def save! = copy(from: database, to: template)

    def restore!
      copy(from: template, to: database)
    end

    def database = config.database
    def template = "#{database}_template"
    def config = ActiveRecord::Base.configurations.find_db_config(Rails.env)

    def copy(from:, to:)
      ActiveRecord::Base.establish_connection(config.configuration_hash.merge(database: "postgres"))
      connection = ActiveRecord::Base.connection
      unless connection.select_value("SELECT 1 FROM pg_database WHERE datname = #{connection.quote(from)}")
        abort "データベース #{from} がありません。先に bin/rails db:setup bench:seed を実行してください"
      end

      connection.drop_database(to)
      connection.create_database(to, template: from)
      # 複製で生じた書き込みをここで済ませ、測定中に持ち越さない
      connection.execute("CHECKPOINT")
    ensure
      ActiveRecord::Base.establish_connection(config)
    end
  end
end
