module ThecoreBackgroundJobs
  # Mission Control - Jobs' base controller (its base_controller_class): checks AdminConstraint again
  # on every action, so the monitor stays admins-only even if it were mounted without the route
  # constraint. That check is why Mission Control's HTTP basic auth is off (see the engine).
  # CSRF protection is explicit, whatever the host's default_protect_from_forgery: the monitor's
  # retry and discard buttons are POSTs an admin's browser must only send from the monitor itself.
  class MonitorController < ActionController::Base
    protect_from_forgery with: :exception
    before_action :require_admin

    private

    def require_admin
      head :forbidden unless ThecoreBackgroundJobs::AdminConstraint.matches?(request)
    end
  end
end
