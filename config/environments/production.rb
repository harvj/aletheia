Rails.application.configure do
  config.enable_reloading = false
  config.eager_load = true
  # Releases are immutable, and migrations run as an account that cannot write to them.
  config.active_record.dump_schema_after_migration = false
  config.consider_all_requests_local = false
  config.assume_ssl = true
  config.force_ssl = true
  config.log_tags = [:request_id]
  config.logger = ActiveSupport::TaggedLogging.logger($stdout)
end
