require "test_helper"

# THECORE_JOB_RETRIES and THECORE_FAILED_JOBS_KEPT are read once at boot, so each case boots the
# dummy app in a fresh process.
class JobFailurePolicyBootTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  # Runs a failing ProbeJob through ActiveJob::Base.execute, as a worker does, then every retry the
  # (test) adapter received, until none is left. Prints executions and reported failures.
  RUN_FAILING_JOB = <<~'RUBY'.freeze
    path = ARGV.first || File.join(Dir.tmpdir, "probe-#{Process.pid}.log")
    reported = []
    ThecoreBackgroundJobs.on_job_failure { |failure| reported << failure }
    adapter = ActiveJob::Base.queue_adapter
    pending = [ProbeJob.new(path, fail: true).serialize]
    until pending.empty?
      begin
        ActiveJob::Base.execute(pending.shift)
      rescue RuntimeError
        nil
      end
      pending.concat(adapter.enqueued_jobs.map { |j| j.except(:job, :args, :queue, :at, :priority).stringify_keys })
      adapter.enqueued_jobs.clear
    end
    puts "executions=#{File.readlines(path).size}"
    puts "reported=#{reported.size}"
  RUBY

  def run_failing_job(env = {})
    output, status = boot_app(RUN_FAILING_JOB, env)
    assert status.success?, output
    [output[/^executions=(\d+)$/, 1].to_i, output[/^reported=(\d+)$/, 1].to_i]
  end


  test "BGJ-015 by default a failing job runs once and is reported once" do
    assert_equal [1, 1], run_failing_job
  end

  test "BGJ-015 THECORE_JOB_RETRIES=2 retries a failing job twice, and reports it once, after the last attempt" do
    assert_equal [3, 1], run_failing_job("THECORE_JOB_RETRIES" => "2")
  end

  test "BGJ-015 blank or 0 THECORE_JOB_RETRIES keeps retries off" do
    assert_equal [1, 1], run_failing_job("THECORE_JOB_RETRIES" => "0")
    assert_equal [1, 1], run_failing_job("THECORE_JOB_RETRIES" => " ")
  end

  test "BGJ-015 BGJ-016 valid values are read with surrounding blanks" do
    output, status = boot_app(<<~'RUBY', "THECORE_JOB_RETRIES" => " 3 ", "THECORE_FAILED_JOBS_KEPT" => "5")
      puts "retries=#{ThecoreBackgroundJobs::JobFailurePolicy.retries} kept=#{ThecoreBackgroundJobs::JobFailurePolicy.failed_jobs_kept}"
    RUBY
    assert status.success?, output
    assert_match(/^retries=3 kept=5$/, output)
  end

  # A typo must never silently re-enable retries or keep every failed payload.
  test "BGJ-015 BGJ-016 an invalid retries or kept value refuses to boot, naming the variable" do
    [
      ["THECORE_JOB_RETRIES", "yes"], ["THECORE_JOB_RETRIES", "-1"], ["THECORE_JOB_RETRIES", "1.5"],
      ["THECORE_FAILED_JOBS_KEPT", "0"], ["THECORE_FAILED_JOBS_KEPT", "all"]
    ].each do |variable, value|
      output, status = boot_app("puts 'booted'", variable => value)
      assert_not status.success?, "#{variable}=#{value.inspect} booted:\n#{output}"
      assert_includes output, "#{variable}=#{value.inspect} is not valid"
      assert_includes output, "ThecoreBackgroundJobs::JobFailurePolicy::InvalidValue"
    end
  end

  test "BGJ-028 BGJ-016 production runs on Solid Queue keeping no finished job; test stays on :test" do
    output, status = boot_app(<<~'RUBY', "RAILS_ENV" => "production", "SECRET_KEY_BASE" => "x" * 64)
      puts "adapter=#{ActiveJob::Base.queue_adapter_name}"
      puts "preserve_finished_jobs=#{SolidQueue.preserve_finished_jobs}"
    RUBY
    assert status.success?, output
    assert_match(/^adapter=solid_queue$/, output)
    assert_match(/^preserve_finished_jobs=false$/, output)
    assert_equal "test", ActiveJob::Base.queue_adapter_name
  end
end
