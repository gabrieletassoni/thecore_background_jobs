require "fugit"

module ThecoreBackgroundJobs
  # The cron_for_* Settings (ThecoreSettings ns "schedules", key "cron_for_<job_name>") are the only
  # place a schedule lives (thecore ADR 0017): no recurring.yml, no other schedule file. Each non-blank one is
  # a Solid Queue dynamic recurring task keyed by the job's class name, on the installation's
  # _default queue; a blank one switches its job off. The defaults come from the hosts' seeds.
  #
  # Solid Queue's scheduler doesn't see a task edited in place, so a changed schedule is unscheduled
  # and scheduled again (a new row, which the running scheduler picks up within its polling interval).
  # Every dynamic task belongs to a Setting: sync! removes the ones no Setting asks for any more.
  module Schedules
    NAMESPACE = "schedules".freeze
    KEY_PREFIX = "cron_for_".freeze

    module_function

    # The Setting key for +job_class_name+: "ImportAllJob" -> "cron_for_import_all_job".
    def setting_key(job_class_name)
      "#{KEY_PREFIX}#{job_class_name.to_s.underscore}"
    end

    # The job class a Setting key names: "cron_for_import_all_job" -> "ImportAllJob".
    def job_class_name(setting_key)
      setting_key.to_s.delete_prefix(KEY_PREFIX).camelize
    end

    def schedule_key?(ns, key)
      ns.to_s == NAMESPACE && key.to_s.start_with?(KEY_PREFIX)
    end

    # Every cron_for_* Setting, blank ones included.
    def settings
      key = ThecoreSettings::Setting.arel_table[:key]
      ThecoreSettings::Setting.where(ns: NAMESPACE)
                              .where(key.matches("#{ActiveRecord::Base.sanitize_sql_like(KEY_PREFIX)}%", nil, true))
    end

    # The job class names that have a cron_for_* Setting, blank ones included: ["ImportAllJob", ...].
    def setting_job_names
      settings.order(:key).pluck(:key).map { |key| job_class_name(key) }
    end

    # Writes the cron_for_* Setting of +job_class_name+ (blank = off); the Setting's callback then
    # schedules or unschedules the task after commit. The API for code that sets a schedule
    # (seeds, the first-boot import of the old schedules). Returns the Setting.
    def write(job_class_name, cron)
      setting = ThecoreSettings::Setting.find_or_initialize_by(ns: NAMESPACE, key: setting_key(job_class_name))
      setting.raw = cron.to_s
      setting.save!
      setting
    end

    # Makes the dynamic recurring tasks match the cron_for_* Settings: schedules the missing ones,
    # reschedules the changed ones, unschedules those whose Setting is blank, orphan or gone. Run at
    # boot and after every committed change to a cron_for_* Setting. Never raises: a database not
    # migrated yet (the boot that runs db:migrate) or unreachable only logs.
    def sync!
      return unless tables_ready?

      wanted = desired_tasks
      SolidQueue::RecurringTask.dynamic.where.not(key: wanted.keys).find_each { |task| unschedule(task.key) }
      wanted.each { |key, options| schedule(key, **options) }
      wanted.keys
    rescue ActiveRecord::ActiveRecordError => e
      log(:warn, "schedules not loaded (#{e.class}: #{e.message})")
      nil
    end

    # { "ImportAllJob" => { class: "ImportAllJob", schedule: "...", queue: "..._default" } } for every
    # usable cron_for_* Setting; logs and skips blank or disabled (off), orphan, non-job and invalid
    # ones.
    def desired_tasks
      settings.order(:key).each_with_object({}) do |setting, tasks|
        cron = active_cron(setting) or next

        class_name = job_class_name(setting.key)
        constant = class_name.safe_constantize
        if constant.nil?
          log(:warn, "Setting #{setting.key} names #{class_name}, which doesn't exist: not scheduled")
          next
        end
        unless constant.is_a?(Class) && constant < ActiveJob::Base
          log(:warn, "Setting #{setting.key} names #{class_name}, which isn't an ActiveJob job: not scheduled")
          next
        end
        unless Fugit::Cron.parse(cron)
          log(:error, "Setting #{setting.key} = #{cron.inspect} is not a cron: #{class_name} not scheduled")
          next
        end

        tasks[class_name] = { class: class_name, schedule: cron, queue: ThecoreBackgroundJobs.queue_name(:default) }
      end
    end

    # The Setting's cron, nil when blank or the Setting is disabled: its job is off (BGJ-021).
    def active_cron(setting)
      cron = setting.raw.to_s.squish
      cron if cron.present? && setting.enabled != false
    end

    def schedule(key, **options)
      current = SolidQueue::RecurringTask.find_by(key: key)
      return if current && !current.static && same?(current, options)

      SolidQueue::RecurringTask.transaction do
        current&.destroy!
        SolidQueue.schedule_recurring_task(key, **options)
      end
      log(:info, "#{key} scheduled: #{options[:schedule]}")
    rescue ActiveRecord::RecordNotUnique
      # Another process booting at the same time scheduled it first.
    rescue ActiveRecord::RecordInvalid => e
      log(:error, "#{key} not scheduled: #{e.message}")
    end

    def unschedule(key)
      SolidQueue::RecurringTask.dynamic.where(key: key).destroy_all
      log(:info, "#{key} unscheduled")
    end

    def same?(task, options)
      task.class_name == options[:class] && task.schedule == options[:schedule] && task.queue_name == options[:queue]
    end

    def tables_ready?
      BootSafety.tables_ready?(SolidQueue::RecurringTask, ThecoreSettings::Setting)
    end

    def log(level, message)
      BootSafety.log("schedules", level, message)
    end
  end
end
