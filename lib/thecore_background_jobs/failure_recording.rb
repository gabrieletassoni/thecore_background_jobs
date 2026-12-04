module ThecoreBackgroundJobs
  # Prepended to ActiveJob::Base (JobFailurePolicy.apply!), so every job is covered: the host's
  # ApplicationJob subclasses, ActionMailer::MailDeliveryJob (deliver_later) and the ATOMs' jobs,
  # which inherit from ActiveJob::Base. It wraps perform_now rather than perform (around_perform):
  # an exception that leaves perform_now is the job's final failure. A retry_on still has attempts
  # left handles it inside and returns, and an ActiveJob::DeserializationError (a record deleted
  # after enqueue) is raised before the perform callbacks, where around_perform never sees it.
  # The failure is passed to the failure handlers, then re-raised, so Solid Queue keeps the failed
  # execution.
  module FailureRecording
    def perform_now
      super
    rescue Exception => e # rubocop:disable Lint/RescueException -- re-raised right away
      ThecoreBackgroundJobs.record_job_failure(ThecoreBackgroundJobs::JobFailure.from_job(self, e))
      raise
    end
  end
end
