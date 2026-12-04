# The jobs monitor: Mission Control - Jobs at ThecoreBackgroundJobs.monitor_path (/jobs), admins only
# (ThecoreBackgroundJobs::AdminConstraint, the rule the previous monitor had). The previous monitor's
# path and its sub-paths redirect there for good (301), for bookmarks and old links.
Rails.application.routes.draw do
  constraints(ThecoreBackgroundJobs::AdminConstraint) do
    mount MissionControl::Jobs::Engine => ThecoreBackgroundJobs.monitor_path
  end

  match "#{ENV.fetch("RAILS_RELATIVE_URL_ROOT", "/")}/sidekiq(/*path)".squeeze("/"),
    to: redirect(ThecoreBackgroundJobs.monitor_path), via: :all, format: false
end
