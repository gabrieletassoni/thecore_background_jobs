module ThecoreBackgroundJobs
  # Who may open the jobs monitor: a signed-in user (Devise's :user scope, read from Warden) whose
  # admin? is true. The rule the previous monitor had (`authenticate :user, ->(u) { u.admin? }`),
  # without depending on Devise: anonymous visitors and non-admins get a 404 from the router.
  module AdminConstraint
    def self.matches?(request)
      user = request.env["warden"]&.authenticate(scope: :user)
      user.respond_to?(:admin?) && user.admin? ? true : false
    end
  end
end
