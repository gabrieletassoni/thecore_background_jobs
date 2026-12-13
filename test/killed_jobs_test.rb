require "test_helper"

# A job whose worker process died never leaves perform_now: Solid Queue fails it when it prunes the
# dead process (ClaimedExecution.fail_all_with), and that is reported through the failure hook too.
class KilledJobsTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  setup do
    @reported = []
    @handler = ThecoreBackgroundJobs.on_job_failure { |failure| @reported << failure }
  end

  teardown { ThecoreBackgroundJobs.remove_job_failure_handler(@handler) }

  test "BGJ-020 jobs failed with their dead process are reported and pruned to THECORE_FAILED_JOBS_KEPT" do
    record = ProbeRecord.create!(name: "subject")
    with_solid_queue_adapter do
      ProbeJob.perform_later(tmp_path("a"), record)
      ProbeMailer.failing_email(tmp_path("b"), "SECRET-PDF-PAYLOAD").deliver_later
    end
    process = SolidQueue::Process.register(kind: "Worker", pid: 999_999, name: "worker-dead", hostname: "gone")
    SolidQueue::ReadyExecution.claim(ThecoreBackgroundJobs.queue_names, 10, process.id)
    assert_equal 2, SolidQueue::ClaimedExecution.count

    error = SolidQueue::Processes::ProcessExitError.new(Process::Status.wait(Process.spawn("exit 9")))
    SolidQueue::ClaimedExecution.where(process_id: process.id).fail_all_with(error)

    assert_equal %w[ProbeJob ProbeMailer#failing_email], @reported.map(&:job_name).sort
    assert_equal [record.to_global_id.to_s], @reported.find { |f| f.job_name == "ProbeJob" }.global_ids
    assert(@reported.all? { |f| f.error.equal?(error) })
    assert_not_includes @reported.map { |f| f.to_h.except(:error) }.inspect, "SECRET-PDF-PAYLOAD"
    assert_equal 1, SolidQueue::FailedExecution.count
  end
end
