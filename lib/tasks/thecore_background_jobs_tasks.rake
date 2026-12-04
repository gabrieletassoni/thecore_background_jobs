namespace :thecore_background_jobs do
  desc "Imports the pending jobs and the effective schedules left in Redis (REDIS_URL) again, even if done at boot"
  task redis_import: :environment do
    summary = ThecoreBackgroundJobs::RedisImport.run!(force: true)
    puts(summary ? summary.to_json : "Nothing imported: see the log (REDIS_URL unset, Redis unreachable or another process importing)")
  end
end
