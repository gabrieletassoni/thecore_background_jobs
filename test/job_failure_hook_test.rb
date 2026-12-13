require "test_helper"

# The failure hook (ThecoreBackgroundJobs.on_job_failure) in-process, on the test adapter: every
# ActiveJob job, mail jobs included, is reported once when it finally fails, without its arguments,
# and its error is re-raised.
class JobFailureHookTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  setup do
    @reported = []
    @handler = ThecoreBackgroundJobs.on_job_failure { |failure| @reported << failure }
    @path = Rails.root.join("tmp", "probe-#{SecureRandom.hex(4)}.log").to_s
  end

  teardown do
    ThecoreBackgroundJobs.remove_job_failure_handler(@handler)
    FileUtils.rm_f(@path)
  end

  def executions = File.exist?(@path) ? File.readlines(@path).size : 0

  test "BGJ-017 a failing job straight from ActiveJob::Base is reported once, without arguments, and re-raised" do
    record = ProbeRecord.create!(name: "subject")
    job = ProbeJob.new(@path, record, fail: true)

    error = assert_raises(RuntimeError) { job.perform_now }
    assert_equal "probe failed", error.message

    assert_equal 1, @reported.size
    failure = @reported.first
    assert_equal "ProbeJob", failure.job_name
    assert_equal ThecoreBackgroundJobs.queue_name(:default), failure.queue
    assert_equal job.job_id, failure.job_id
    assert_equal [record.to_global_id.to_s], failure.global_ids
    assert_same error, failure.error
    assert_equal "RuntimeError: probe failed", failure.error_message
    assert_not_includes failure.to_h.except(:error).inspect, @path, "the arguments must never reach the handlers"
  end

  test "BGJ-017 a failing ApplicationJob is reported the same way" do
    assert_raises(RuntimeError) { ApplicationProbeJob.perform_now(@path) }
    assert_equal ["ApplicationProbeJob"], @reported.map(&:job_name)
  end

  test "BGJ-017 a failing deliver_later mail is reported as Mailer#action, without its arguments" do
    ProbeMailer.failing_email(@path, "SECRET-PDF-PAYLOAD").deliver_later

    assert_raises(Net::SMTPFatalError) { perform_enqueued_jobs }

    assert_equal 1, @reported.size
    failure = @reported.first
    assert_equal "ProbeMailer#failing_email", failure.job_name
    assert_equal ThecoreBackgroundJobs.queue_name(:mailers), failure.queue
    assert_equal "Net::SMTPFatalError: 552 message size exceeds limit", failure.error_message
    assert_not_includes failure.to_h.except(:error).inspect, "SECRET-PDF-PAYLOAD"
  end

  test "BGJ-015 nothing is retried by default: a failed job runs once and nothing is enqueued again" do
    ProbeJob.perform_later(@path, fail: true)

    assert_raises(RuntimeError) { perform_enqueued_jobs }

    assert_equal 1, executions
    assert_empty enqueued_jobs
    assert_equal 1, @reported.size
  end

  test "BGJ-017 a job whose record was deleted after enqueue (DeserializationError) is reported with its GlobalID" do
    record = ProbeRecord.create!(name: "gone")
    ProbeJob.perform_later(@path, record)
    gid = record.to_global_id.to_s
    record.destroy!

    assert_raises(ActiveJob::DeserializationError) { perform_enqueued_jobs }

    assert_equal 1, @reported.size
    assert_equal "ProbeJob", @reported.first.job_name
    assert_equal [gid], @reported.first.global_ids
  end

  test "BGJ-017 a successful job reports nothing" do
    ProbeJob.perform_now(@path)
    assert_empty @reported
  end

  test "BGJ-018 a handler that raises is logged and skipped: the other handlers run and the job's own error is raised" do
    broken = ThecoreBackgroundJobs.on_job_failure { |_| raise "handler broke" }
    ThecoreBackgroundJobs.on_job_failure(ThecoreBackgroundJobs.job_failure_handlers.delete(@handler) && @handler)

    error = assert_raises(RuntimeError) { ProbeJob.perform_now(@path, fail: true) }
    assert_equal "probe failed", error.message
    assert_equal 1, @reported.size
  ensure
    ThecoreBackgroundJobs.remove_job_failure_handler(broken)
  end

  test "BGJ-018 registering the same handler twice calls it once; anything not callable is refused" do
    ThecoreBackgroundJobs.on_job_failure(@handler)
    assert_raises(RuntimeError) { ProbeJob.perform_now(@path, fail: true) }
    assert_equal 1, @reported.size

    assert_raises(ArgumentError) { ThecoreBackgroundJobs.on_job_failure(Object.new) }
  end

  test "BGJ-019 every app logs each failure through DiscardedJobLogger, never the arguments" do
    assert_includes ThecoreBackgroundJobs.job_failure_handlers, ThecoreBackgroundJobs::DiscardedJobLogger

    log = StringIO.new
    previous = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(log)
    ProbeMailer.failing_email(@path, "SECRET-PDF-PAYLOAD").deliver_later
    assert_raises(Net::SMTPFatalError) { perform_enqueued_jobs }

    assert_match(/Background job ProbeMailer#failing_email failed: queue=#{ThecoreBackgroundJobs.queue_name(:mailers)} job_id=\S+ .*error=Net::SMTPFatalError: 552/, log.string)
    assert_not_includes log.string, "SECRET-PDF-PAYLOAD"
  ensure
    Rails.logger = previous
  end

  test "BGJ-018 a removed handler is no longer called" do
    other = []
    handler = ThecoreBackgroundJobs.on_job_failure { |failure| other << failure }
    ThecoreBackgroundJobs.remove_job_failure_handler(handler)

    assert_raises(RuntimeError) { ProbeJob.perform_now(@path, fail: true) }

    assert_empty other
    assert_equal 1, @reported.size
  end
end
