module ThecoreBackgroundJobs
  # Jobs whose worker died (killed, OOM, container stop past the shutdown timeout) never leave
  # perform_now, so FailureRecording can't see them. Solid Queue fails them later, when it prunes the
  # dead process, inside the "fail_many_claimed.solid_queue" event: this listener passes each of them
  # to the failure handlers when the event finishes. Pruning the failed executions waits until then
  # (in_progress?), or it could delete a job before it is reported.
  module KilledJobs
    EVENT = "fail_many_claimed.solid_queue".freeze
    STATE_KEY = :thecore_background_jobs_failing_killed_jobs

    def self.subscribe!
      @subscribe ||= ActiveSupport::Notifications.subscribe(EVENT, Listener.new)
    end

    def self.in_progress?
      ActiveSupport::IsolatedExecutionState[STATE_KEY].present?
    end

    def self.record(job_ids, error)
      SolidQueue::Job.where(id: Array(job_ids)).find_each do |job|
        ThecoreBackgroundJobs.record_job_failure(JobFailure.from_job_data(job.arguments, error))
      end
    rescue StandardError => e
      Rails.logger.error("ThecoreBackgroundJobs could not record jobs failed with their process: #{e.class}: #{e.message}")
    end

    class Listener
      def start(_name, _id, _payload)
        ActiveSupport::IsolatedExecutionState[STATE_KEY] = true
      end

      def finish(_name, _id, payload)
        ActiveSupport::IsolatedExecutionState[STATE_KEY] = nil
        KilledJobs.record(payload[:job_ids], payload[:error])
        FailedJobsPruning.prune_safely
      end
    end
  end
end
