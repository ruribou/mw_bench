Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  config.consider_all_requests_local = false

  # リクエストごとのログ出力は測定のノイズになるため、既定ではwarn以上だけを出す。
  config.logger = ActiveSupport::TaggedLogging.logger(STDOUT)
  config.log_level = ENV.fetch("RAILS_LOG_LEVEL", "warn")

  config.cache_store = :null_store
  config.active_support.report_deprecations = false
  config.active_record.dump_schema_after_migration = true
end
