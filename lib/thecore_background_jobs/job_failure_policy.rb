module ThecoreBackgroundJobs
  # What happens to a failed background job, app-wide, read from the container's environment at boot
  # (docs/adr/0001-failed-jobs-recorded-not-retried.md):
  #
  # - THECORE_JOB_RETRIES: how many times a failed job is retried. Unset or blank = 0, none. N > 0 adds
  #   one `retry_on StandardError, attempts: N + 1` to ActiveJob::Base, so every job, mail jobs and the
  #   ATOMs' own jobs included, is retried N times.
  # - THECORE_FAILED_JOBS_KEPT: how many failed executions Solid Queue keeps (solid_queue_failed_executions,
  #   payload and arguments included). Unset or blank = 1, the latest, visible in the jobs monitor.
  #
  # Any other value refuses to boot: a typo must never silently re-enable retries or keep every
  # failed payload. Required, not autoloaded: the engine's initializers need it.
  module JobFailurePolicy
    RETRIES_VARIABLE = "THECORE_JOB_RETRIES".freeze
    KEPT_VARIABLE = "THECORE_FAILED_JOBS_KEPT".freeze
    DEFAULT_RETRIES = 0
    DEFAULT_KEPT = 1

    class InvalidValue < StandardError; end

    # Validates both variables (raising InvalidValue, so the app refuses to boot), then, when
    # ActiveJob loads, records every failure (FailureRecording) and adds the global retry_on.
    def self.apply!
      retries = self.retries
      failed_jobs_kept

      ActiveSupport.on_load(:active_job) do
        prepend ThecoreBackgroundJobs::FailureRecording unless self < ThecoreBackgroundJobs::FailureRecording
        retry_on StandardError, attempts: retries + 1, wait: :polynomially_longer if retries.positive?
      end
    end

    def self.retries
      whole_number_from_env(RETRIES_VARIABLE, default: DEFAULT_RETRIES, minimum: 0, expected: "a whole number >= 0")
    end

    def self.failed_jobs_kept
      whole_number_from_env(KEPT_VARIABLE, default: DEFAULT_KEPT, minimum: 1, expected: "a whole number >= 1")
    end

    # The whole number in the environment variable, default when unset or blank; raises InvalidValue
    # on anything else or below minimum.
    def self.whole_number_from_env(variable, default:, minimum:, expected:)
      raw = ENV.fetch(variable, nil)
      return default if raw.nil? || raw.strip.empty?

      value = raw.strip
      return value.to_i if value.match?(/\A\d+\z/) && value.to_i >= minimum

      raise InvalidValue, "#{variable}=#{raw.inspect} is not valid: use #{expected}, or leave it unset (default #{default})"
    end
    private_class_method :whole_number_from_env
  end
end
