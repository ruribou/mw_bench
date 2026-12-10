namespace :bench do
  desc "固定シードのテストデータを作り、初期状態として保存する（冪等）"
  task seed: :environment do
    require Rails.root.join("lib/bench/dataset")
    require Rails.root.join("lib/bench/snapshot")

    Bench::Dataset.load!
    [ User, Character, UserCharacter, Score ].each { |model| puts "#{model.table_name}: #{model.count}" }
    Bench::Snapshot.save!
  end

  desc "DBをbench:seed直後の状態に戻す（サーバーは止めておくこと）"
  task reset: :environment do
    require Rails.root.join("lib/bench/snapshot")

    Bench::Snapshot.restore!
  end

  # docker compose up -d の直後はまだ接続を受け付けないことがある
  task wait_for_db: :environment do
    config = ActiveRecord::Base.configurations.find_db_config(Rails.env).configuration_hash
    deadline = Time.now + 60
    begin
      PG.connect(host: config[:host], port: config[:port], user: config[:username],
        password: config[:password], dbname: "postgres", connect_timeout: 3).close
    rescue PG::ConnectionBad
      raise if Time.now > deadline
      sleep 0.5
      retry
    end
  end
end

task "db:create" => "bench:wait_for_db"
