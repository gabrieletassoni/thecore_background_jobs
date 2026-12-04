module ThecoreBackgroundJobs
  # The failure handler every app gets (registered by the engine): one line in the Rails log per
  # failed job, with its identity and the error, never its arguments.
  module DiscardedJobLogger
    def self.call(failure)
      Rails.logger.error(
        "Background job #{failure.job_name} failed: queue=#{failure.queue} job_id=#{failure.job_id} " \
        "global_ids=#{failure.global_ids.join(",")} error=#{failure.error_message}"
      )
    end
  end
end
