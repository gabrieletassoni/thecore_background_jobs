module ThecoreBackgroundJobs
  # What the boot-time steps (Schedules.sync!, RedisImport.run!) share: they must never break a boot,
  # including the one that runs db:migrate on a database without their tables yet.
  module BootSafety
    module_function

    # True when every model's table exists; false when one doesn't or the database can't be reached.
    def tables_ready?(*models)
      models.all?(&:table_exists?)
    rescue ActiveRecord::ActiveRecordError
      false
    end

    # Logs +message+ at +level+ as "ThecoreBackgroundJobs <component>: <message>". Returns nil.
    def log(component, level, message)
      Rails.logger.public_send(level, "ThecoreBackgroundJobs #{component}: #{message}")
      nil
    end
  end
end
