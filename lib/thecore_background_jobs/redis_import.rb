require "erb"
require "json"
require "yaml"
require "redis-client"

module ThecoreBackgroundJobs
  # The first boot after the update from Sidekiq to Solid Queue (thecore ADR 0017,
  # thecore_background_jobs#8). Every customer update is a Cold-start update, and nothing pending or
  # scheduled may be lost, so the first boot with REDIS_URL set:
  #
  # - moves this installation's pending jobs (the lists "queue:<name>" of its own queues,
  #   ThecoreBackgroundJobs.queue_names, exactly those: another installation sharing the Redis keeps
  #   its own) and its scheduled ones (the "schedule" sorted set, scored by the epoch they run at) to
  #   Solid Queue, keeping their time. ActiveJob payloads (Sidekiq's JobWrapper) are deserialised as
  #   they are; native workers become their ActiveJob jobs (NATIVE_WORKERS). Each payload is deleted
  #   from Redis only after its Solid Queue row is committed; one whose job class isn't there stays in
  #   Redis and is counted as left_in_redis;
  # - skips "retry", "dead" and "failed" (empty or log-only since host ADR 0029), logging their sizes;
  # - writes the effective schedules into the cron_for_* Settings through Schedules.write: from
  #   sidekiq-scheduler's "schedules" hash (minus the jobs its "sidekiq-scheduler:states" switched
  #   off), or, when Redis has none, the host's config/sidekiq.yml. A job with a cron_for_* Setting
  #   that isn't scheduled there gets a blank Setting (off: ACME ExportTasksJob). With neither source
  #   the Settings are left alone;
  # - logs a summary (jobs per queue, scheduled, left, skipped, schedules written) to the Rails log and,
  #   when the host has an IntegrationLog model, as an "info" IntegrationLog entry, so the installer
  #   can tell an empty import.
  #
  # Once per installation: a complete run writes the Setting thecore_background_jobs.redis_import_done_at
  # (MARKER_NS/MARKER_KEY) and later boots skip it without connecting to Redis; delete that Setting, or
  # run `rails thecore_background_jobs:redis_import` (force), to run it again. Re-running is safe: a
  # payload already in Solid Queue (same ActiveJob job id; a native worker's jid becomes the job id)
  # is only deleted from Redis, so a crash between the commit and the delete enqueues nothing twice. A
  # PostgreSQL advisory lock keeps the backend and the worker, booting together, from importing at
  # the same time. Redis is read with redis-client only: this is the one shipped file that knows
  # Sidekiq's Redis layout (test/gemspec_dependencies_test.rb allows it). It stays until every
  # installation has run it.
  module RedisImport
    MARKER_NS = "thecore_background_jobs".freeze
    MARKER_KEY = "redis_import_done_at".freeze
    ACTIVE_JOB_WRAPPERS = ["Sidekiq::ActiveJob::Wrapper", "ActiveJob::QueueAdapters::SidekiqAdapter::JobWrapper"].freeze
    # Native workers of the ATOMs (old class name => the ActiveJob job that replaced it), mapped by
    # name: the gems that define them are not required here.
    NATIVE_WORKERS = {
      "PrintWorker" => "PrintJob", # thecore_print_commons, same arguments
      "ImportItemCodesFromXlsWorker" => "ImportItemCodesFromXlsJob" # thecore-example-items-importer
    }.freeze
    SKIPPED_SETS = %w[retry dead failed].freeze
    SCHEDULES_KEY = "schedules".freeze
    SCHEDULE_STATES_KEY = "sidekiq-scheduler:states".freeze
    SUMMARY_DESCRIPTION = "Redis import at the first boot on Solid Queue".freeze
    LOCK_ID = 7_017_000_008 # pg advisory lock: thecore ADR 0017, thecore_background_jobs#8

    module_function

    # Runs the import unless it has already run (+force+ runs it again). Returns the summary, or nil
    # when nothing ran: REDIS_URL blank, tables not migrated, already done, another process importing,
    # Redis or the database unreachable (logged; the next boot tries again). Never raises.
    def run!(redis_url: ENV["REDIS_URL"], force: false, scheduler_config: default_scheduler_config)
      return if redis_url.blank?
      return unless tables_ready?
      return if done? && !force

      ActiveRecord::Base.with_connection do |connection|
        return log(:info, "another process is importing") unless connection.select_value("SELECT pg_try_advisory_lock(#{LOCK_ID})")

        begin
          return if done? && !force

          import(RedisClient.new(url: redis_url), scheduler_config)
        ensure
          connection.select_value("SELECT pg_advisory_unlock(#{LOCK_ID})")
        end
      end
    rescue RedisClient::Error => e
      log(:warn, "Redis not reachable, nothing imported (#{e.class}: #{e.message})")
    rescue ActiveRecord::ActiveRecordError => e
      log(:warn, "not run (#{e.class}: #{e.message})")
    end

    def done?
      ThecoreSettings::Setting.where(ns: MARKER_NS, key: MARKER_KEY).where.not(raw: [nil, ""]).exists?
    end

    def import(redis, scheduler_config)
      summary = { queues: {}, scheduled: 0, already_imported: 0, left_in_redis: 0 }
      ThecoreBackgroundJobs.queue_names.each { |queue| import_queue(redis, queue, summary) }
      import_scheduled(redis, summary)
      summary[:skipped] = SKIPPED_SETS.index_with { |name| size_of(redis, name) }
      summary[:schedules_source], schedules = effective_schedules(redis, scheduler_config)
      summary[:schedules] = schedules ? write_schedules(schedules) : {}
      mark_done!
      log_summary(summary)
      summary
    ensure
      redis.close
    end

    # Oldest first: Sidekiq pushes on the left and pops on the right.
    def import_queue(redis, queue, summary)
      key = "queue:#{queue}"
      redis.call("LRANGE", key, 0, -1).reverse_each do |raw|
        next unless move(raw, Time.current, summary) { redis.call("LREM", key, 1, raw) }

        summary[:queues][queue] = summary[:queues].fetch(queue, 0) + 1
      end
    end

    def import_scheduled(redis, summary)
      queues = ThecoreBackgroundJobs.queue_names
      pairs(redis.call("ZRANGE", "schedule", 0, -1, "WITHSCORES")).each do |raw, score|
        next unless queues.include?(parse(raw)&.fetch("queue", nil))
        next unless move(raw, Time.at(score.to_f), summary) { redis.call("ZREM", "schedule", raw) }

        summary[:scheduled] += 1
      end
    end

    # Enqueues the payload +raw+ on Solid Queue at +at+ (unless a job with its id is already there),
    # then yields to delete it from Redis. Returns true when it was enqueued now.
    def move(raw, at, summary)
      job = active_job_for(parse(raw))
      unless job
        summary[:left_in_redis] += 1
        log(:warn, "left in Redis, no job class for it: #{raw.truncate(200)}")
        return false
      end

      enqueued = !SolidQueue::Job.exists?(active_job_id: job.job_id)
      SolidQueue::Job.enqueue(job, scheduled_at: at) if enqueued
      summary[:already_imported] += 1 unless enqueued
      yield
      enqueued
    end

    # The ActiveJob job a Redis payload stands for, or nil when its class isn't defined here.
    def active_job_for(payload)
      return unless payload

      if ACTIVE_JOB_WRAPPERS.include?(payload["class"]) || payload.key?("wrapped")
        data = Array(payload["args"]).first
        return unless data.is_a?(Hash) && active_job_class(data["job_class"])

        ActiveJob::Base.deserialize(data)
      elsif (klass = active_job_class(NATIVE_WORKERS[payload["class"]]))
        klass.new(*Array(payload["args"])).tap { |job| job.job_id = payload["jid"] if payload["jid"].present? }
      end
    end

    def active_job_class(name)
      klass = name.to_s.safe_constantize
      klass if klass.is_a?(Class) && klass <= ActiveJob::Base
    end

    # [source, { "JobClass" => cron or "" }]: sidekiq-scheduler's hash in Redis, else the host's
    # sidekiq.yml, else [nil, nil].
    def effective_schedules(redis, scheduler_config)
      configs = to_hash(redis.call("HGETALL", SCHEDULES_KEY)).transform_values { |json| parse(json) || {} }
      if configs.any?
        states = to_hash(redis.call("HGETALL", SCHEDULE_STATES_KEY)).transform_values { |json| parse(json) || {} }
        ["redis", crons(configs, states)]
      elsif (configs = schedules_in_file(scheduler_config))
        ["sidekiq.yml", crons(configs, {})]
      else
        [nil, nil]
      end
    end

    # A job runs on its cron unless switched off (its "enabled", overridden by its state's, which
    # sidekiq-scheduler keys by the schedule's name). A native worker's schedule goes to the
    # ActiveJob job that replaced it (NATIVE_WORKERS), so its cron_for_* Setting names the new job.
    def crons(configs, states)
      configs.each_with_object({}) do |(name, config), crons|
        enabled = states.fetch(name, {}).fetch("enabled", config.fetch("enabled", true))
        cron = config["cron"].to_s.squish
        job = config["class"].presence || name
        crons[NATIVE_WORKERS.fetch(job, job)] = enabled && enabled.to_s != "false" ? cron : ""
      end
    end

    def schedules_in_file(path)
      return unless path && File.file?(path)

      yaml = YAML.safe_load(ERB.new(File.read(path)).result, permitted_classes: [Symbol], aliases: true)
      yaml = yaml.is_a?(Hash) ? yaml.deep_stringify_keys : {}
      schedule = yaml.dig("scheduler", "schedule") || yaml["schedule"]
      schedule.transform_values { |config| config.is_a?(Hash) ? config : {} } if schedule.is_a?(Hash) && schedule.any?
    rescue StandardError => e
      log(:warn, "#{path} not read (#{e.class}: #{e.message})")
      nil
    end

    # Writes each schedule, and blanks every other cron_for_* Setting. Returns what it wrote.
    def write_schedules(crons)
      others = ThecoreSettings::Setting.where(ns: Schedules::NAMESPACE).where("key LIKE ?", "#{Schedules::KEY_PREFIX}%")
        .pluck(:key).map { |key| Schedules.job_class_name(key) } - crons.keys
      crons.merge(others.index_with { "" }).each { |job, cron| Schedules.write(job, cron) }
    end

    def mark_done!
      setting = ThecoreSettings::Setting.find_or_initialize_by(ns: MARKER_NS, key: MARKER_KEY)
      setting.update!(raw: Time.current.utc.iso8601,
                      label: "Redis import at the first boot on Solid Queue: done at (delete to run it again)")
    end

    def log_summary(summary)
      data = summary.deep_stringify_keys
      log(:info, "#{SUMMARY_DESCRIPTION}: #{data.to_json}")
      integration_log = "IntegrationLog".safe_constantize
      return unless integration_log.is_a?(Class) && integration_log < ActiveRecord::Base && integration_log.table_exists?

      integration_log.create!(severity: "info", description: SUMMARY_DESCRIPTION, data: data)
    rescue ActiveRecord::ActiveRecordError => e
      log(:warn, "summary not written to IntegrationLog (#{e.class}: #{e.message})")
    end

    def size_of(redis, key)
      case redis.call("TYPE", key)
      when "zset" then redis.call("ZCARD", key)
      when "list" then redis.call("LLEN", key)
      when "set" then redis.call("SCARD", key)
      when "hash" then redis.call("HLEN", key)
      else 0
      end
    end

    # WITHSCORES answers flat under RESP2, in pairs under RESP3.
    def pairs(reply) = reply.first.is_a?(Array) ? reply : reply.each_slice(2).to_a

    def to_hash(reply) = reply.is_a?(Hash) ? reply : reply.each_slice(2).to_h

    def parse(json)
      JSON.parse(json)
    rescue JSON::ParserError
      nil
    end

    def default_scheduler_config
      Rails.root.join("config", "sidekiq.yml")
    end

    def tables_ready?
      SolidQueue::Job.table_exists? && ThecoreSettings::Setting.table_exists?
    rescue ActiveRecord::ActiveRecordError
      false
    end

    def log(level, message)
      Rails.logger.public_send(level, "ThecoreBackgroundJobs Redis import: #{message}")
      nil
    end
  end
end
