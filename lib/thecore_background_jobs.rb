require "solid_queue"
require "mission_control/jobs"
require "thecore_settings"
require "thecore_background_jobs/job_failure_policy"
require "thecore_background_jobs/job_failure"
require "thecore_background_jobs/discarded_job_logger"
require "thecore_background_jobs/failure_recording"
require "thecore_background_jobs/failed_jobs_pruning"
require "thecore_background_jobs/killed_jobs"
require "thecore_background_jobs/admin_constraint"
require "thecore_background_jobs/engine"

module ThecoreBackgroundJobs
  # The queues of this installation, named "<COMPOSE_PROJECT_NAME>_<purpose>" ("notset_" when unset):
  # config/initializers/queues_config.rb assigns them, and config/solid_queue/queue.yml makes the
  # worker poll exactly these (exact names: Solid Queue's fastest query).
  QUEUE_PURPOSES = %w[default mailers storage_analysis storage_purge mailbox_incinerate mailbox_routing].freeze

  def self.queue_name(purpose)
    "#{ENV["COMPOSE_PROJECT_NAME"].presence || "notset"}_#{purpose}"
  end

  def self.queue_names
    QUEUE_PURPOSES.map { |purpose| queue_name(purpose) }
  end

  # Where the jobs monitor (Mission Control - Jobs, admins only) is mounted: "/jobs" under
  # RAILS_RELATIVE_URL_ROOT. The admin UI links and frames this path, never a literal.
  def self.monitor_path
    "#{ENV.fetch("RAILS_RELATIVE_URL_ROOT", "/")}/jobs".squeeze("/")
  end

  # The failure hook. Registers +handler+ (anything responding to call(failure), or a block), called
  # once for every background job that finally fails, whatever its class (ActiveJob::Base, mail jobs
  # included) and whatever made it fail: an exception left perform_now after the retries
  # THECORE_JOB_RETRIES allows, or its worker died. It receives a ThecoreBackgroundJobs::JobFailure
  # (job name, queue, job id, GlobalIDs, error; never the arguments). A handler that raises is logged
  # and skipped; the job's own error is still raised. Registering the same handler twice is a no-op.
  # The engine registers DiscardedJobLogger; a host adds its own from an initializer, e.g.
  #   ThecoreBackgroundJobs.on_job_failure(JobFailureLog)
  # Returns the handler.
  def self.on_job_failure(handler = nil, &block)
    handler ||= block
    raise ArgumentError, "on_job_failure needs a handler responding to call(failure), or a block" unless handler.respond_to?(:call)

    @job_failure_handlers = (job_failure_handlers + [handler]).uniq
    handler
  end

  def self.remove_job_failure_handler(handler)
    @job_failure_handlers = job_failure_handlers - [handler]
  end

  def self.job_failure_handlers
    @job_failure_handlers ||= []
  end

  # Passes +failure+ (a JobFailure) to every handler; never raises.
  def self.record_job_failure(failure)
    job_failure_handlers.each do |handler|
      handler.call(failure)
    rescue StandardError => e
      Rails.logger.error("ThecoreBackgroundJobs failure handler #{handler} raised #{e.class}: #{e.message}")
    end
  end

  def self.email_setup
    # Fill variables with the correct values
    domain = ThecoreSettings::Setting.where(ns: :smtp, key: :domain).first.raw
    address = ThecoreSettings::Setting.where(ns: :smtp, key: :address).first.raw
    port = ThecoreSettings::Setting.where(ns: :smtp, key: :port).first.raw.to_i
    enable_starttls_auto = ThecoreSettings::Setting.where(ns: :smtp, key: :enable_starttls_auto).first.raw == "true"
    user_name = ThecoreSettings::Setting.where(ns: :smtp, key: :user_name).first.raw
    password = ThecoreSettings::Setting.where(ns: :smtp, key: :password).first.raw
    authentication = ThecoreSettings::Setting.where(ns: :smtp, key: :authentication).first.raw

    delivery_options = { 
      domain: domain, 
      address: address, 
      port: port, 
      enable_starttls_auto: enable_starttls_auto
    }
    # Other Options
    delivery_options.merge!({user_name: user_name}) unless user_name.blank?
    delivery_options.merge!({password: password}) unless password.blank?
    delivery_options.merge!({authentication: authentication}) unless authentication.blank? || authentication == "none"
    delivery_options
  end

  # Cron schedules move to Solid Queue's recurring tasks in thecore_background_jobs#7 (S1.2); until
  # then nothing loads them.
  def self.update_cron_schedules
    Rails.logger.info "Thecore Background Jobs: cron schedules are not loaded yet (thecore_background_jobs#7)"
  end
end
