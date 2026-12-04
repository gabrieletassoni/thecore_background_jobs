module ThecoreBackgroundJobs
  # Mission Control - Jobs' base controller (its base_controller_class): checks AdminConstraint again
  # on every action, so the monitor stays admins-only even if it were mounted without the route
  # constraint. That check is why Mission Control's HTTP basic auth is off (see the engine).
  class MonitorController < ActionController::Base
    before_action :require_admin

    private

    def require_admin
      head :forbidden unless ThecoreBackgroundJobs::AdminConstraint.matches?(request)
    end
  end
end
