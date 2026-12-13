require "test_helper"
require "minitest/mock"

# The cron_for_* Settings (ns "schedules") are the only place a schedule lives: each non-blank one is
# a Solid Queue dynamic recurring task on the installation's _default queue, a blank one switches
# its job off (thecore_background_jobs#7, thecore ADR 0017).
class SchedulesTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  IMAS_IMPORT_CRON = "2 6,16,26,36,46,56 * * * *".freeze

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

  def schedule!(key, raw)
    setting = ThecoreSettings::Setting.find_or_initialize_by(ns: "schedules", key: key)
    setting.update!(raw: raw)
    setting
  end

  def tasks = SolidQueue::RecurringTask.dynamic.order(:key).to_a

  test "BGJ-022 a cron_for_* Setting becomes one dynamic recurring task on the _default queue, six-field cron kept" do
    schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)

    assert_equal 1, tasks.size
    task = tasks.first
    assert_equal "ProbeScheduledJob", task.key
    assert_equal "ProbeScheduledJob", task.class_name
    assert_equal IMAS_IMPORT_CRON, task.schedule
    assert_equal ThecoreBackgroundJobs.queue_name(:default), task.queue_name
    assert_equal Time.utc(2026, 12, 4, 10, 16, 2), task.next_time_after(Time.utc(2026, 12, 4, 10, 6, 2))
  end

  test "BGJ-022 changing the Setting replaces the task with a new one, which a running scheduler picks up" do
    setting = schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)
    before = tasks.first

    setting.update!(raw: "0 17 2 * * *")

    assert_equal ["0 17 2 * * *"], tasks.map(&:schedule)
    assert_not_equal before.id, tasks.first.id, "Solid Queue's scheduler tracks tasks by id: an edit in place goes unseen"
  end

  test "BGJ-022 saving the same cron again leaves the task alone" do
    setting = schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)
    before = tasks.first

    setting.update!(raw: "  2  6,16,26,36,46,56 * * * * ", label: "touched")

    assert_equal [before.id], tasks.map(&:id)
  end

  test "BGJ-022 blanking the Setting switches the job off, and setting it again switches it back on" do
    setting = schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)

    setting.update!(raw: "")
    assert_empty tasks

    setting.update!(raw: IMAS_IMPORT_CRON)
    assert_equal ["ProbeScheduledJob"], tasks.map(&:key)
  end

  test "BGJ-021 enabled false switches the job off, enabled true switches it back on" do
    setting = schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)

    setting.update!(enabled: false)
    assert_empty tasks

    setting.update!(enabled: true)
    assert_equal ["ProbeScheduledJob"], tasks.map(&:key)
  end

  test "BGJ-022 deleting the Setting switches the job off" do
    schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON).destroy!

    assert_empty tasks
  end

  test "BGJ-023 a Setting naming a job class that doesn't exist only logs a warning" do
    log = capture_log do
      schedule!("cron_for_no_such_job", "0 * * * *")
      schedule!("cron_for_probe_scheduled_job", "0 * * * *")
    end

    assert_equal ["ProbeScheduledJob"], tasks.map(&:key)
    assert_match(/cron_for_no_such_job names NoSuchJob, which doesn't exist/, log)
  end

  test "BGJ-023 a Setting naming a constant that isn't an ActiveJob job switches it off with a warning" do
    log = capture_log do
      schedule!("cron_for_probe_record", "0 * * * *") # an ActiveRecord model
      schedule!("cron_for_comparable", "0 * * * *")   # a module
      schedule!("cron_for_probe_scheduled_job", "0 * * * *")
    end

    assert_equal ["ProbeScheduledJob"], tasks.map(&:key)
    assert_match(/cron_for_probe_record names ProbeRecord, which isn't an ActiveJob job: not scheduled/, log)
    assert_match(/cron_for_comparable names Comparable, which isn't an ActiveJob job: not scheduled/, log)
  end

  test "BGJ-023 a cron that doesn't parse switches the job off and logs an error instead of raising" do
    setting = schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)

    log = capture_log { setting.update!(raw: "every now and then") }

    assert_empty tasks
    assert_match(/cron_for_probe_scheduled_job = "every now and then" is not a cron/, log)
  end

  test "BGJ-021 other Settings in the schedules namespace are not schedules" do
    schedule!("long_term_stocks_days", "30")

    assert_empty tasks
  end

  test "BGJ-025 Schedules.write is how code sets a schedule, blank included" do
    ThecoreBackgroundJobs::Schedules.write("ProbeScheduledJob", "0 0 8,14 * * *")
    assert_equal "0 0 8,14 * * *", ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_probe_scheduled_job").raw
    assert_equal ["0 0 8,14 * * *"], tasks.map(&:schedule)

    ThecoreBackgroundJobs::Schedules.write("ProbeScheduledJob", "")
    assert_empty tasks
  end

  test "BGJ-025 setting_job_names lists the jobs with a cron_for_* Setting, blank ones included, and nothing else" do
    schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)
    schedule!("cron_for_probe_job", "")
    schedule!("cronXforXlookalike", "0 * * * *") # "_" is literal, not LIKE's any-character
    schedule!("long_term_stocks_days", "30")
    ThecoreSettings::Setting.where(ns: "other").delete_all
    ThecoreSettings::Setting.create!(ns: "other", key: "cron_for_other_job", raw: "0 * * * *")

    assert_equal %w[ProbeJob ProbeScheduledJob], ThecoreBackgroundJobs::Schedules.setting_job_names
  ensure
    ThecoreSettings::Setting.where(ns: "other").delete_all
  end

  test "BGJ-022 sync! drops dynamic tasks no Setting asks for, and recreates missing ones" do
    schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON)
    SolidQueue::RecurringTask.delete_all
    SolidQueue.schedule_recurring_task("ProbeJob", class: "ProbeJob", schedule: "0 * * * *")

    ThecoreBackgroundJobs::Schedules.sync!

    assert_equal ["ProbeScheduledJob"], tasks.map(&:key)
  end

  def capture_log
    io = StringIO.new
    logger = ActiveSupport::Logger.new(io)
    Rails.logger.broadcast_to(logger)
    yield
    io.string
  ensure
    Rails.logger.stop_broadcasting_to(logger)
  end

  test "BGJ-024 another process scheduling the same task first is no error" do
    raising = ->(*) { raise ActiveRecord::RecordNotUnique, "duplicate key" }

    SolidQueue.stub(:schedule_recurring_task, raising) do
      assert_nothing_raised { schedule!("cron_for_probe_scheduled_job", IMAS_IMPORT_CRON) }
    end
  end
end
