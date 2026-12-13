require "test_helper"

# The worker configuration the gem ships (config/solid_queue/queue.yml), as bin/jobs reads it.
class WorkerConfigurationTest < ActiveSupport::TestCase
  def processes = SolidQueue::Configuration.new.configured_processes

  test "BGJ-026 bin/jobs reads the gem's queue.yml and recurring.yml when the host has none" do
    assert_equal File.join(ThecoreBackgroundJobs::Engine::GEM_ROOT, "config/solid_queue/queue.yml"), ENV["SOLID_QUEUE_CONFIG"]
    assert_equal File.join(ThecoreBackgroundJobs::Engine::GEM_ROOT, "config/solid_queue/recurring.yml"), ENV["SOLID_QUEUE_RECURRING_SCHEDULE"]
    assert SolidQueue::Configuration.new.valid?
  end

  test "BGJ-027 one worker polls this installation's queues by name every second; one dispatcher and one scheduler" do
    by_kind = processes.group_by(&:kind)
    assert_equal [:dispatcher, :scheduler, :worker], by_kind.keys.sort

    worker = by_kind[:worker].sole.attributes
    assert_equal ThecoreBackgroundJobs.queue_names, worker[:queues]
    assert_equal 1, worker[:polling_interval]
    assert_equal 1, by_kind[:dispatcher].sole.attributes[:polling_interval]
    assert by_kind[:scheduler].sole.attributes[:dynamic_tasks_enabled]
  end

  test "BGJ-012 the queues are <COMPOSE_PROJECT_NAME>_<purpose>, the same the app enqueues mail and storage jobs on" do
    prefix = ENV["COMPOSE_PROJECT_NAME"].presence || "notset"
    assert_equal %w[default mailers storage_analysis storage_purge mailbox_incinerate mailbox_routing].map { |p| "#{prefix}_#{p}" },
      ThecoreBackgroundJobs.queue_names
    assert_equal "#{prefix}_mailers", ActionMailer::Base.deliver_later_queue_name.to_s
    assert_includes ThecoreBackgroundJobs.queue_names, ActiveStorage.queues[:analysis]
    assert_includes ThecoreBackgroundJobs.queue_names, ActiveStorage.queues[:purge]
  end
end
