module ThecoreBackgroundJobs
  class Engine < ::Rails::Engine
    GEM_ROOT = File.expand_path("../..", __dir__)

    # config.thecore_background_jobs.redis_import_at_boot: whether the boot runs the first-boot Redis
    # import (RedisImport.run!). On by default; a host turns it off in config/environments/test.rb
    # (`thecore_background_jobs:install` writes the line), so its test boots never move the
    # development Redis's jobs into the test database. `rails thecore_background_jobs:redis_import`
    # still runs it.
    config.thecore_background_jobs = ActiveSupport::OrderedOptions.new
    config.thecore_background_jobs.redis_import_at_boot = true

    # Finished jobs are deleted at once: only pending and failed ones stay in the database.
    config.solid_queue.preserve_finished_jobs = false

    # The jobs monitor (Mission Control - Jobs, mounted by config/routes.rb) always reads Solid Queue,
    # whatever the environment's adapter, and only behind MonitorController's admin check: that check
    # replaces Mission Control's HTTP basic auth, which is therefore off. Set here, in the shared
    # configuration, so Mission Control's before_initialize picks them up.
    config.mission_control.jobs.adapters = Set[:solid_queue]
    config.mission_control.jobs.base_controller_class = "ThecoreBackgroundJobs::MonitorController"
    config.mission_control.jobs.http_basic_auth_enabled = false

    # The worker's configuration ships with the gem: queue.yml (the installation's queues) and an
    # empty recurring.yml (no static tasks; the scheduler runs the dynamic ones). A host's own
    # config/queue.yml or config/recurring.yml, or SOLID_QUEUE_CONFIG / SOLID_QUEUE_RECURRING_SCHEDULE,
    # still win. Set as environment variables so every entry point reads them: bin/jobs,
    # `rails solid_queue:start`, and the jobs monitor.
    initializer "thecore_background_jobs.solid_queue_config" do |app|
      { "SOLID_QUEUE_CONFIG" => "queue.yml", "SOLID_QUEUE_RECURRING_SCHEDULE" => "recurring.yml" }.each do |variable, file|
        next if ENV[variable].present? || app.root.join("config", file).exist?

        ENV[variable] = File.join(GEM_ROOT, "config", "solid_queue", file)
      end
    end

    # Validates THECORE_JOB_RETRIES and THECORE_FAILED_JOBS_KEPT (an invalid value refuses to boot,
    # web and worker alike) and attaches the failure policy to ActiveJob::Base.
    initializer "thecore_background_jobs.job_failure_policy" do
      ThecoreBackgroundJobs::JobFailurePolicy.apply!
      ThecoreBackgroundJobs.on_job_failure(ThecoreBackgroundJobs::DiscardedJobLogger)
      ThecoreBackgroundJobs::KilledJobs.subscribe!
    end

    config.to_prepare do
      SolidQueue::FailedExecution.include(ThecoreBackgroundJobs::FailedJobsPruning)
    end
  end
end
