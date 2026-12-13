require "test_helper"

# The cron_for_* Settings against a real bin/jobs worker (its scheduler polls the dynamic tasks) and a
# fresh boot of the app.
class SchedulesWorkerTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  EVERY_SECOND = "* * * * * *".freeze

  def setup
    super
    clean_schedules!
  end

  def teardown
    clean_schedules!
    super
  end

  def clean_schedules!
    ThecoreSettings::Setting.where(ns: "schedules").delete_all
    SolidQueue::RecurringTask.delete_all
  end

  test "BGJ-022 a schedule set while the worker runs starts its job, and blanking it stops the job, without a restart" do
    log = tmp_path("scheduled.log")
    phase = :waiting_for_scheduler
    blanked_at = nil
    last_size = nil
    last_change = nil
    stopped_after = nil

    run_worker(env: { "THECORE_BG_JOBS_SCHEDULE_LOG" => log }, timeout: 90) do
      case phase
      when :waiting_for_scheduler
        if SolidQueue::Process.where(kind: "Scheduler").exists?
          ThecoreBackgroundJobs::Schedules.write("ProbeScheduledJob", EVERY_SECOND)
          phase = :running
        end
        false
      when :running
        if lines_of(log).size >= 2
          ThecoreBackgroundJobs::Schedules.write("ProbeScheduledJob", "")
          blanked_at = last_change = Time.now
          last_size = lines_of(log).size
          phase = :blanked
        end
        false
      when :blanked
        # The scheduler reloads its dynamic tasks every 5 s, and jobs it already enqueued still run,
        # so wait until the every-second job has been quiet for 4 s, at most 30 s after blanking.
        size = lines_of(log).size
        if size != last_size
          last_size = size
          last_change = Time.now
        end
        if Time.now - last_change > 4
          stopped_after = last_change - blanked_at
          true
        else
          Time.now - blanked_at > 30
        end
      end
    end

    assert_equal ["ran #{ThecoreBackgroundJobs.queue_name(:default)}"], lines_of(log).uniq
    assert stopped_after, "the blanked schedule kept running for 30 s"
    assert_operator stopped_after, :<, 20, "the job stops once the scheduler has reloaded the blanked schedule"
  end

  test "BGJ-022 at boot each non-blank cron_for_* Setting becomes a dynamic task, a blank or orphan one doesn't" do
    ThecoreSettings::Setting.insert_all!([
      { ns: "schedules", key: "cron_for_probe_scheduled_job", raw: "2 6,16,26,36,46,56 * * * *", kind: "string" },
      { ns: "schedules", key: "cron_for_probe_job", raw: "", kind: "string" },
      { ns: "schedules", key: "cron_for_no_such_job", raw: "0 * * * *", kind: "string" }
    ], record_timestamps: true)
    assert_empty SolidQueue::RecurringTask.all, "insert_all runs no callback"

    output, status = boot_app(<<~RUBY)
      puts SolidQueue::RecurringTask.dynamic.pluck(:key, :schedule, :queue_name).inspect
    RUBY

    assert status.success?, output
    assert_includes output, [["ProbeScheduledJob", "2 6,16,26,36,46,56 * * * *", ThecoreBackgroundJobs.queue_name(:default)]].inspect
  end
end
