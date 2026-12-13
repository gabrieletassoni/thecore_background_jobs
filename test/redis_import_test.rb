require "test_helper"

# The first boot after the update to Solid Queue imports what Sidekiq left in Redis: the
# installation's pending and scheduled jobs, and the effective cron schedules
# (thecore_background_jobs#8, thecore ADR 0017).
class RedisImportTest < ActiveSupport::TestCase
  include SolidQueueTestHelper
  include RedisTestHelper

  RedisImport = ThecoreBackgroundJobs::RedisImport
  IMPORT_CRON = "2 6,16,26,36,46,56 * * * *".freeze

  def setup
    super
    clean_settings!
  end

  def teardown
    clean_settings!
    super
  end

  def clean_settings!
    ThecoreSettings::Setting.where(ns: [Schedules::NAMESPACE, RedisImport::MARKER_NS]).delete_all
    SolidQueue::RecurringTask.delete_all
  end

  Schedules = ThecoreBackgroundJobs::Schedules

  def default_queue = ThecoreBackgroundJobs.queue_name(:default)

  def import!(**options)
    RedisImport.run!(redis_url: redis_url, scheduler_config: tmp_path("missing-sidekiq.yml"), **options)
  end

  def cron_setting(job_class_name) = ThecoreSettings::Setting.find_by(ns: "schedules", key: Schedules.setting_key(job_class_name))&.raw

  def task_keys = SolidQueue::RecurringTask.dynamic.order(:key).pluck(:key)

  test "BGJ-031 2 queued and 1 scheduled job of this installation run on Solid Queue at their times, another installation's stays in Redis" do
    path = tmp_path("runs.log")
    record = ProbeRecord.create!(name: "subject")
    push_active_job(ProbeJob.new(path, record))
    push_active_job(ProbeJob.new(path), wrapper: "ActiveJob::QueueAdapters::SidekiqAdapter::JobWrapper")
    at = 3.seconds.from_now.round(3)
    push_active_job(ProbeJob.new(path), at: at)
    push_active_job(ProbeJob.new(path).tap { |j| j.queue_name = "otherinstallation_default" })

    import!

    assert_equal 0, queue_length(default_queue)
    assert_equal 0, scheduled_count
    assert_equal 1, queue_length("otherinstallation_default"), "another installation's job stays in Redis"
    assert_equal 3, SolidQueue::Job.count
    assert_equal [default_queue], SolidQueue::Job.distinct.pluck(:queue_name)
    assert_equal 2, SolidQueue::ReadyExecution.count
    assert_in_delta at.to_f, SolidQueue::ScheduledExecution.sole.scheduled_at.to_f, 0.001, "the scheduled job keeps its time"

    run_worker { lines_of(path).size == 3 && SolidQueue::Job.count.zero? }

    assert_includes lines_of(path), "ran #{record.to_global_id}", "arguments (GlobalIDs included) survive the import"
    assert_operator Time.current, :>=, at
  end

  test "BGJ-032 running the import twice enqueues nothing twice, even when Redis still holds an imported payload" do
    path = tmp_path("runs.log")
    payload = push_active_job(ProbeJob.new(path))
    push_active_job(ProbeJob.new(path), at: 1.hour.from_now)

    import!
    import!(force: true)
    assert_equal 2, SolidQueue::Job.count

    # A crash between the Solid Queue commit and the Redis delete leaves the payload behind.
    redis.call("LPUSH", "queue:#{default_queue}", JSON.generate(payload))
    import!(force: true)

    assert_equal 2, SolidQueue::Job.count
    assert_equal 0, queue_length(default_queue)
  end

  test "BGJ-032 the import runs once per installation: once done, a later run changes nothing" do
    import!
    assert RedisImport.done?

    push_active_job(ProbeJob.new(tmp_path("runs.log")))
    redis_schedule("ProbeScheduledJob", "cron" => IMPORT_CRON, "class" => "ProbeScheduledJob")

    assert_nil import!
    assert_equal 0, SolidQueue::Job.count
    assert_equal 1, queue_length(default_queue)
    assert_nil cron_setting("ProbeScheduledJob")
  end

  test "BGJ-032 no REDIS_URL: nothing happens" do
    ThecoreSettings::Setting.create!(ns: "schedules", key: Schedules.setting_key("ProbeJob"), raw: IMPORT_CRON)

    assert_nil RedisImport.run!(redis_url: nil)
    assert_nil RedisImport.run!(redis_url: "")

    assert_not RedisImport.done?
    assert_equal IMPORT_CRON, cron_setting("ProbeJob")
    assert_equal 0, SolidQueue::Job.count
  end

  test "BGJ-033 schedules hash without a job that has a Setting: the Setting is blanked and the job has no recurring task" do
    # IMAS: ExportTasksJob has its Setting, but isn't in sidekiq-scheduler's schedules.
    ThecoreSettings::Setting.create!(ns: "schedules", key: Schedules.setting_key("ProbeJob"), raw: "0 3 * * * *")
    ThecoreSettings::Setting.create!(ns: "schedules", key: Schedules.setting_key("ProbeScheduledJob"), raw: "0 0 * * * *")
    redis_schedule("ProbeScheduledJob", "cron" => IMPORT_CRON, "class" => "ProbeScheduledJob",
                                        "queue" => default_queue, "description" => "imports")

    summary = import!

    assert_equal "", cron_setting("ProbeJob")
    assert_equal IMPORT_CRON, cron_setting("ProbeScheduledJob"), "the effective cron, the one Redis held"
    assert_equal ["ProbeScheduledJob"], task_keys
    assert_equal({ "ProbeScheduledJob" => IMPORT_CRON, "ProbeJob" => "" }, summary[:schedules])
    assert_equal "redis", summary[:schedules_source]
  end

  test "BGJ-033 a job switched off in sidekiq-scheduler's states is not scheduled" do
    redis_schedule("ProbeScheduledJob", "cron" => IMPORT_CRON, "class" => "ProbeScheduledJob")
    redis.call("HSET", "sidekiq-scheduler:states", "ProbeScheduledJob", JSON.generate("enabled" => false))

    import!

    assert_equal "", cron_setting("ProbeScheduledJob")
    assert_empty task_keys
  end

  test "BGJ-033 a native worker's schedule in Redis becomes its ActiveJob job's Setting" do
    redis_schedule("ImportItemCodesFromXlsWorker", "cron" => IMPORT_CRON, "class" => "ImportItemCodesFromXlsWorker")
    redis_schedule("Print labels", "cron" => "0 0 7 * * *", "class" => "PrintWorker")

    summary = import!

    assert_equal IMPORT_CRON, ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_import_item_codes_from_xls_job")&.raw
    assert_equal "0 0 7 * * *", ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_print_job")&.raw
    assert_nil ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_import_item_codes_from_xls_worker")
    assert_equal({ "ImportItemCodesFromXlsJob" => IMPORT_CRON, "PrintJob" => "0 0 7 * * *" }, summary[:schedules])
  end

  test "BGJ-033 a native worker switched off in sidekiq-scheduler's states stays off under its ActiveJob job" do
    redis_schedule("ImportItemCodesFromXlsWorker", "cron" => IMPORT_CRON, "class" => "ImportItemCodesFromXlsWorker")
    redis.call("HSET", "sidekiq-scheduler:states", "ImportItemCodesFromXlsWorker", JSON.generate("enabled" => false))
    ThecoreSettings::Setting.create!(ns: "schedules", key: "cron_for_import_item_codes_from_xls_job", raw: "0 3 * * * *")

    summary = import!

    assert_equal "", ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_import_item_codes_from_xls_job")&.raw
    assert_equal({ "ImportItemCodesFromXlsJob" => "" }, summary[:schedules])
  end

  test "BGJ-033 a native worker's schedule in the host's sidekiq.yml becomes its ActiveJob job's Setting" do
    yml = tmp_path("sidekiq.yml")
    File.write(yml, <<~YAML)
      :scheduler:
        :schedule:
          ImportItemCodesFromXlsWorker:
            cron: "#{IMPORT_CRON}"
          PrintWorker:
            cron: "0 0 7 * * *"
            enabled: false
    YAML

    summary = RedisImport.run!(redis_url: redis_url, scheduler_config: yml)

    assert_equal IMPORT_CRON, ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_import_item_codes_from_xls_job")&.raw
    assert_equal "", ThecoreSettings::Setting.find_by(ns: "schedules", key: "cron_for_print_job")&.raw
    assert_equal "sidekiq.yml", summary[:schedules_source]
  end

  test "BGJ-033 no schedules in Redis: the host's sidekiq.yml schedule is the effective one" do
    yml = tmp_path("sidekiq.yml")
    File.write(yml, <<~YAML)
      :queues:
        - <%= "\#{ENV['COMPOSE_PROJECT_NAME'] || 'notset'}_default" %>
      :scheduler:
        :dynamic: true
        :schedule:
          ProbeScheduledJob:
            cron: "#{IMPORT_CRON}"
            queue: <%= "\#{ENV['COMPOSE_PROJECT_NAME'] || 'notset'}_default" %>
            description:
              "Imports."
    YAML
    ThecoreSettings::Setting.create!(ns: "schedules", key: Schedules.setting_key("ProbeJob"), raw: "0 3 * * * *")

    summary = RedisImport.run!(redis_url: redis_url, scheduler_config: yml)

    assert_equal IMPORT_CRON, cron_setting("ProbeScheduledJob")
    assert_equal "", cron_setting("ProbeJob")
    assert_equal "sidekiq.yml", summary[:schedules_source]
  end

  test "BGJ-033 no schedules in Redis nor a sidekiq.yml: the Settings are left alone" do
    ThecoreSettings::Setting.create!(ns: "schedules", key: Schedules.setting_key("ProbeJob"), raw: "0 3 * * * *")

    summary = import!

    assert_equal "0 3 * * * *", cron_setting("ProbeJob")
    assert_nil summary[:schedules_source]
  end

  test "BGJ-031 retry, dead and failed are skipped and logged, and stay in Redis" do
    redis.call("ZADD", "retry", "1", JSON.generate("class" => "X"))
    redis.call("ZADD", "dead", "1", JSON.generate("class" => "Y"))
    redis.call("ZADD", "dead", "2", JSON.generate("class" => "Z"))

    summary = import!

    assert_equal({ "retry" => 1, "dead" => 2, "failed" => 0 }, summary[:skipped])
    assert_equal 1, redis.call("ZCARD", "retry")
    assert_equal 2, redis.call("ZCARD", "dead")
    assert_equal 0, SolidQueue::Job.count
  end

  test "BGJ-031 a native worker's payload becomes its ActiveJob job, or stays in Redis when that job isn't installed" do
    Object.const_set(:PrintJob, Class.new(ActiveJob::Base) {
      queue_as { ThecoreBackgroundJobs.queue_name(:default) }
      def perform(ip, port, text) = nil
    })
    at = 1.hour.from_now.round(3)
    push_native("PrintWorker", ["10.0.0.9", 9100, "^XA^XZ"], queue: default_queue, at: at)
    push_native("ImportItemCodesFromXlsWorker", [], queue: default_queue)

    summary = import!

    job = SolidQueue::Job.sole
    assert_equal "PrintJob", job.class_name
    assert_equal ["10.0.0.9", 9100, "^XA^XZ"], ActiveJob::Arguments.deserialize(job.arguments["arguments"])
    assert_in_delta at.to_f, job.scheduled_at.to_f, 0.001
    assert_equal 1, queue_length(default_queue), "ImportItemCodesFromXlsJob isn't installed here: the payload waits in Redis"
    assert_equal 1, summary[:left_in_redis]
  ensure
    Object.send(:remove_const, :PrintJob) if Object.const_defined?(:PrintJob, false)
  end

  test "BGJ-031 a payload whose job class no longer exists stays in Redis" do
    payload = push_active_job(ProbeJob.new(tmp_path("runs.log")))
    redis.call("DEL", "queue:#{default_queue}")
    gone = payload.merge("wrapped" => "GoneJob", "args" => [payload["args"][0].merge("job_class" => "GoneJob")])
    redis.call("LPUSH", "queue:#{default_queue}", JSON.generate(gone))

    summary = import!

    assert_equal 0, SolidQueue::Job.count
    assert_equal 1, queue_length(default_queue)
    assert_equal 1, summary[:left_in_redis]
    assert RedisImport.done?, "logged and done: the payload stays for an operator to inspect"
  end

  test "BGJ-035 the suite never reaches a real Redis: every RedisClient of the test environment is the fake" do
    assert_instance_of FakeRedisClient, RedisClient.new(url: "redis://localhost:6379/0")
    output, status = boot_app("puts RedisClient.new(url: 'redis://localhost:6379/0').class")
    assert status.success?, output
    assert_equal "FakeRedisClient", output.lines.last.strip
  end

  test "BGJ-032 Redis unreachable: logged, not done, retried at the next boot" do
    assert_nil RedisImport.run!(redis_url: FakeRedisClient::UNREACHABLE_URL)
    assert_not RedisImport.done?
  end

  test "BGJ-034 the summary is an IntegrationLog info entry when the host has IntegrationLog" do
    Object.const_set(:IntegrationLog, Class.new(ApplicationRecord) { self.table_name = "integration_logs" })
    IntegrationLog.delete_all
    push_active_job(ProbeJob.new(tmp_path("runs.log")))
    push_active_job(ProbeJob.new(tmp_path("runs.log")), at: 1.hour.from_now)

    import!

    log = IntegrationLog.sole
    assert_equal "info", log.severity
    assert_match(/Redis import/, log.description)
    assert_equal({ default_queue => 1 }, log.data["queues"])
    assert_equal 1, log.data["scheduled"]
  ensure
    IntegrationLog.delete_all if defined?(IntegrationLog)
    Object.send(:remove_const, :IntegrationLog) if Object.const_defined?(:IntegrationLog, false)
  end

  test "BGJ-034 without IntegrationLog the summary goes to the Rails log only" do
    assert_not defined?(::IntegrationLog)
    output = StringIO.new
    previous = Rails.logger
    Rails.logger = ActiveSupport::Logger.new(output)
    push_active_job(ProbeJob.new(tmp_path("runs.log")))

    import!

    assert_match(/Redis import.*#{default_queue}/, output.string)
  ensure
    Rails.logger = previous
  end

  # The dummy leaves redis_import_at_boot at the gem's default here: on.
  test "BGJ-032 the first boot with REDIS_URL set imports" do
    push_active_job(ProbeJob.new(tmp_path("runs.log")))

    output, status = boot_app("puts ThecoreBackgroundJobs::RedisImport.done?", "REDIS_URL" => redis_url, **fake_redis_env)

    assert status.success?, output
    assert_equal "true", output.lines.last.strip
    assert_equal 1, SolidQueue::Job.count
    assert_equal 0, queue_length(default_queue)
  end

  test "BGJ-035 with redis_import_at_boot off (a host's test environment) the boot imports nothing, an explicit run still does" do
    push_active_job(ProbeJob.new(tmp_path("runs.log")))

    output, status = boot_app(<<~RUBY, "REDIS_URL" => redis_url, "DUMMY_REDIS_IMPORT_AT_BOOT" => "false", **fake_redis_env)
      puts [Rails.configuration.thecore_background_jobs.redis_import_at_boot, ThecoreBackgroundJobs::RedisImport.done?, SolidQueue::Job.count].inspect
    RUBY

    assert status.success?, output
    assert_equal [false, false, 0].inspect, output.lines.last.strip
    assert_equal 1, queue_length(default_queue), "the job stays in Redis"

    assert ThecoreBackgroundJobs::RedisImport.run!(redis_url: redis_url, force: true), "the rake task's explicit run imports"
    assert_equal 1, SolidQueue::Job.count
  end
end
