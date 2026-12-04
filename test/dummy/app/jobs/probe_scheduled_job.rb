# A job the cron_for_* Settings schedule (Setting cron_for_probe_scheduled_job). Appends a line to
# THECORE_BG_JOBS_SCHEDULE_LOG on each run.
class ProbeScheduledJob < ActiveJob::Base
  queue_as { ThecoreBackgroundJobs.queue_name(:default) }
  # The test environment's adapter is :test; the scheduler in the tests' worker must really enqueue.
  self.queue_adapter = :solid_queue

  def perform
    path = ENV["THECORE_BG_JOBS_SCHEDULE_LOG"]
    File.open(path, "a") { |f| f.puts("ran #{queue_name}") } if path.present?
  end
end
