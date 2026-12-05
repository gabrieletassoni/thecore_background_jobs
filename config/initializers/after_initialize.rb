Rails.application.configure do
  config.after_initialize do
    ThecoreSettings::Setting.include(ThecoreBackgroundSettingsConcern)
    # The cron_for_* Settings become Solid Queue's dynamic recurring tasks (skipped, with a log line,
    # while the database isn't migrated yet).
    ThecoreBackgroundJobs::Schedules.sync!
    # The first boot after the update to Solid Queue, with REDIS_URL set, imports the pending jobs
    # and the effective schedules left in Redis; once done, a single query (thecore ADR 0017). Off
    # where the host sets config.thecore_background_jobs.redis_import_at_boot = false (its tests).
    if Rails.configuration.thecore_background_jobs.redis_import_at_boot
      ThecoreBackgroundJobs::RedisImport.run!
    elsif ENV["REDIS_URL"].present?
      Rails.logger.info("ThecoreBackgroundJobs Redis import at boot is off (redis_import_at_boot = false)")
    end
  end
end
