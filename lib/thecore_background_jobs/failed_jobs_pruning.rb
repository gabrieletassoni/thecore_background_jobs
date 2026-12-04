module ThecoreBackgroundJobs
  # Included in SolidQueue::FailedExecution by the engine: after each failed execution is committed,
  # only the latest THECORE_FAILED_JOBS_KEPT stay (with their jobs); older ones are discarded the
  # way Solid Queue discards a failed job. A failed job holds its arguments, so this bounds what the
  # database keeps, whatever fails. While Solid Queue fails the jobs of a dead process, KilledJobs
  # prunes once they are all reported.
  module FailedJobsPruning
    extend ActiveSupport::Concern

    included do
      after_create_commit :keep_only_latest_failed_executions
    end

    def self.prune!(keep = JobFailurePolicy.failed_jobs_kept)
      job_ids = SolidQueue::FailedExecution.order(id: :desc).offset(keep).pluck(:job_id)
      return if job_ids.empty?

      SolidQueue::FailedExecution.discard_all_from_jobs(SolidQueue::Job.where(id: job_ids).to_a)
    end

    # prune!, logging instead of raising: a failed prune must never fail the worker.
    def self.prune_safely
      prune!
    rescue StandardError => e
      Rails.logger.error("ThecoreBackgroundJobs could not prune failed jobs: #{e.class}: #{e.message}")
    end

    private

    def keep_only_latest_failed_executions
      FailedJobsPruning.prune_safely unless KilledJobs.in_progress?
    end
  end
end
