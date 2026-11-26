puts "Settings Concern from ThecoreBackgroundJobs"
require 'active_support/concern'

module ThecoreBackgroundSettingsConcern
    extend ActiveSupport::Concern
    included do
        after_save :reload_schedules, if: :saved_change_to_raw?
    end

    private

    # Callback, never API: private so model_driven_api's a[methods] can't reach it (it rewrites
    # the Sidekiq cron in Redis, which the read-only guard can't see; private ticket 6314).
    def reload_schedules
        # Reload changes to schedule
        ThecoreBackgroundJobs.update_cron_schedules if self.ns == "schedules" && !self.raw.blank?
    end
end
