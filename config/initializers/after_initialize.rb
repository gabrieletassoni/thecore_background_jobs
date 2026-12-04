Rails.application.configure do
  config.after_initialize do
    ThecoreSettings::Setting.include(ThecoreBackgroundSettingsConcern)
    # The cron_for_* Settings become Solid Queue's dynamic recurring tasks (skipped, with a log line,
    # while the database isn't migrated yet).
    ThecoreBackgroundJobs::Schedules.sync!
    # The first boot after the update to Solid Queue, with REDIS_URL set, imports the pending jobs
    # and the effective schedules left in Redis; once done, a single query (thecore ADR 0017).
    ThecoreBackgroundJobs::RedisImport.run!
  end
end
