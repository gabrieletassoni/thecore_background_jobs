require "active_support/concern"

# Included into ThecoreSettings::Setting (config/initializers/after_initialize.rb): every committed
# create, update or destroy of a cron_for_* Setting makes Solid Queue's dynamic recurring tasks match
# the Settings again (ThecoreBackgroundJobs::Schedules.sync!), so a changed cron reschedules its job
# and a blank or deleted one switches it off, without a restart.
module ThecoreBackgroundSettingsConcern
  extend ActiveSupport::Concern

  included do
    after_commit :reload_schedules
  end

  private

  # Callback, never API: private so model_driven_api's a[methods] can't reach it (it rewrites the
  # job schedules, which the read-only guard can't see; private ticket 6314).
  def reload_schedules
    return unless [[ns, key], [ns_previously_was, key_previously_was]].any? { |n, k| ThecoreBackgroundJobs::Schedules.schedule_key?(n, k) }

    ThecoreBackgroundJobs::Schedules.sync!
  end
end
