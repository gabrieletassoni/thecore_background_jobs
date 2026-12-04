# As a host registers its JobFailureLog: in a worker started by the tests, every failure handed to
# the failure hook is appended as one JSON line to THECORE_BG_JOBS_FAILURE_LOG.
if (log = ENV["THECORE_BG_JOBS_FAILURE_LOG"].presence)
  ThecoreBackgroundJobs.on_job_failure do |failure|
    File.open(log, "a") { |f| f.puts(failure.to_h.merge(error: failure.error_message).to_json) }
  end
end
