require "test_helper"
require "warden"

# The jobs monitor: Mission Control - Jobs at /jobs, for admins only (the constraint /sidekiq had),
# and /sidekiq redirecting to it. The dummy app runs Warden's middleware like a host with Devise.
class JobsMonitorTest < ActionDispatch::IntegrationTest
  include Warden::Test::Helpers
  include SolidQueueTestHelper

  MonitorUser = Struct.new(:admin) do
    def admin? = admin
  end

  teardown { Warden.test_reset! }

  def sign_in(admin:) = login_as(MonitorUser.new(admin), scope: :user, store: false)

  test "the monitor path is /jobs" do
    assert_equal "/jobs", ThecoreBackgroundJobs.monitor_path
  end

  test "an anonymous visitor is denied" do
    assert_monitor_denied
  end

  test "a signed-in user who isn't an admin is denied" do
    sign_in(admin: false)
    assert_monitor_denied
  end

  test "an admin sees the queues without HTTP basic auth" do
    with_solid_queue_adapter { ProbeJob.set(queue: ThecoreBackgroundJobs.queue_name(:default)).perform_later("x") }
    sign_in(admin: true)
    get "/jobs"
    follow_redirect! while response.redirect?
    assert_response :success
    assert_includes response.body, ThecoreBackgroundJobs.queue_name(:default)
  end

  test "an admin sees the recurring tasks" do
    SolidQueue::RecurringTask.create!(key: "probe_every_hour", schedule: "every hour", class_name: "ProbeJob", static: false)
    sign_in(admin: true)
    get "/jobs/applications/dummy/recurring_tasks"
    assert_response :success
    assert_includes response.body, "probe_every_hour"
  ensure
    SolidQueue::RecurringTask.delete_all
  end

  test "an admin sees a failed job and can retry it" do
    job = failed_probe_job
    sign_in(admin: true)
    get "/jobs/applications/dummy/failed/jobs"
    assert_response :success
    assert_includes response.body, job.active_job_id

    sign_in(admin: true)
    post "/jobs/applications/dummy/jobs/#{job.active_job_id}/retry"
    assert_response :redirect
    assert_empty SolidQueue::FailedExecution.all
    assert SolidQueue::ReadyExecution.exists?(job_id: job.id)
  end

  test "an admin can discard a failed job" do
    job = failed_probe_job
    sign_in(admin: true)
    post "/jobs/applications/dummy/jobs/#{job.active_job_id}/discard"
    assert_response :redirect
    assert_not SolidQueue::Job.exists?(job.id)
  end

  test "an admin's retry without the CSRF token is refused and the job stays failed" do
    job = failed_probe_job
    sign_in(admin: true)
    previous = ActionController::Base.allow_forgery_protection
    ActionController::Base.allow_forgery_protection = true
    post "/jobs/applications/dummy/jobs/#{job.active_job_id}/retry"
    assert_response :unprocessable_content
    assert SolidQueue::FailedExecution.exists?(job_id: job.id)
  ensure
    ActionController::Base.allow_forgery_protection = previous
  end

  test "the monitor's own controllers refuse a non-admin even without the route constraint" do
    warden = Struct.new(:user) { def authenticate(scope:) = (user if scope == :user) }
    [nil, MonitorUser.new(false)].each do |user|
      env = Rack::MockRequest.env_for("/jobs", "warden" => warden.new(user))
      status, = MissionControl::Jobs::QueuesController.action(:index).call(env)
      assert_equal 403, status, user.inspect
    end
  end

  test "/sidekiq and its sub-paths redirect permanently to /jobs" do
    %w[/sidekiq /sidekiq/ /sidekiq/retries /sidekiq/recurring-jobs].each do |path|
      get path
      assert_response :moved_permanently, path
      assert_equal "http://www.example.com/jobs", response.location, path
    end
  end

  private

  def assert_monitor_denied
    %w[/jobs /jobs/applications/dummy/failed/jobs].each do |path|
      get path
      assert_response :not_found, path
    end
    post "/jobs/applications/dummy/jobs/x/retry"
    assert_response :not_found
  end

  # A ProbeJob in Solid Queue's failed executions, as a worker leaves it.
  def failed_probe_job
    with_solid_queue_adapter { ProbeJob.set(queue: ThecoreBackgroundJobs.queue_name(:default)).perform_later("x") }
    job = SolidQueue::Job.last
    job.ready_execution.destroy!
    SolidQueue::FailedExecution.create!(job: job, exception: RuntimeError.new("boom"))
    job
  end
end
