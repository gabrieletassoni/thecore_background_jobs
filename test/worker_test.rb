require "test_helper"

# The real thing: jobs enqueued through the Solid Queue adapter, run by the dummy app's bin/jobs
# (the worker container's command) against PostgreSQL.
class WorkerTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  def failed_count = SolidQueue::FailedExecution.count

  test "BGJ-030 a job enqueued by the backend runs in a bin/jobs worker, and the finished job is deleted" do
    path = tmp_path("ok.log")
    with_solid_queue_adapter { ProbeJob.perform_later(path) }
    assert_equal 1, SolidQueue::Job.count

    run_worker { lines_of(path).size == 1 && SolidQueue::Job.count.zero? }

    assert_equal ["ran "], lines_of(path)
  end

  test "BGJ-017 BGJ-016 failing jobs and a failing mail are each run once, reported once without arguments, and only the latest failure is kept" do
    path = tmp_path("runs.log")
    log = tmp_path("failures.log")
    record = ProbeRecord.create!(name: "subject")
    with_solid_queue_adapter do
      ProbeJob.perform_later(path, record, fail: true)
      ApplicationProbeJob.perform_later(path)
      ProbeMailer.failing_email(path, "SECRET-PDF-PAYLOAD").deliver_later
    end

    run_worker(env: { "THECORE_BG_JOBS_FAILURE_LOG" => log }) { lines_of(log).size >= 3 && failed_count == 1 }

    assert_equal 3, lines_of(path).size, "each job runs exactly once"
    failures = failures_in(log)
    assert_equal %w[ApplicationProbeJob ProbeJob ProbeMailer#failing_email], failures.map { |f| f["job_name"] }.sort
    probe = failures.find { |f| f["job_name"] == "ProbeJob" }
    assert_equal [record.to_global_id.to_s], probe["global_ids"]
    assert_equal ThecoreBackgroundJobs.queue_name(:default), probe["queue"]
    assert_not_includes File.read(log), "SECRET-PDF-PAYLOAD"
    assert_not_includes File.read(log), path

    assert_equal 1, failed_count, "THECORE_FAILED_JOBS_KEPT defaults to 1"
    assert_equal 1, SolidQueue::Job.count, "only the kept failure's job is left"
    assert_equal 0, SolidQueue::ReadyExecution.count + SolidQueue::ScheduledExecution.count, "nothing is retried"
  end

  test "BGJ-016 THECORE_FAILED_JOBS_KEPT=2 keeps the latest two failed executions" do
    path = tmp_path("runs.log")
    log = tmp_path("failures.log")
    with_solid_queue_adapter { 3.times { ProbeJob.perform_later(path, fail: true) } }

    run_worker(env: { "THECORE_BG_JOBS_FAILURE_LOG" => log, "THECORE_FAILED_JOBS_KEPT" => "2" }) do
      lines_of(log).size >= 3 && failed_count == 2
    end

    assert_equal 3, lines_of(log).size
    assert_equal 2, failed_count
  end
end
