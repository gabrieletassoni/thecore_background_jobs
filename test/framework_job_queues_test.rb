require "test_helper"

# Rails' and Turbo's own jobs must land on a queue the worker polls (ThecoreBackgroundJobs.queue_names):
# a job left on the literal "default" queue never runs. Queue names are read at boot, so each case
# boots the dummy app in a fresh process with or without COMPOSE_PROJECT_NAME.
class FrameworkJobQueuesTest < ActiveSupport::TestCase
  include SolidQueueTestHelper

  PRINT_QUEUES = <<~'RUBY'.freeze
    {
      "ActiveStorage::AnalyzeJob" => ActiveStorage::AnalyzeJob,
      "ActiveStorage::PurgeJob" => ActiveStorage::PurgeJob,
      "ActiveStorage::TransformJob" => ActiveStorage::TransformJob,
      "ActiveStorage::PreviewImageJob" => ActiveStorage::PreviewImageJob,
      "ActiveStorage::MirrorJob" => ActiveStorage::MirrorJob,
      "Turbo::Streams::BroadcastJob" => Turbo::Streams::BroadcastJob,
      "Turbo::Streams::ActionBroadcastJob" => Turbo::Streams::ActionBroadcastJob,
      "Turbo::Streams::BroadcastStreamJob" => Turbo::Streams::BroadcastStreamJob,
      "ActionMailbox::IncinerationJob" => ActionMailbox::IncinerationJob,
      "ActionMailbox::RoutingJob" => ActionMailbox::RoutingJob
    }.each { |name, klass| puts "#{name}=#{klass.new.queue_name}" }
    puts "polled=#{ThecoreBackgroundJobs.queue_names.join(",")}"
  RUBY

  EXPECTED = {
    "ActiveStorage::AnalyzeJob" => "storage_analysis",
    "ActiveStorage::PurgeJob" => "storage_purge",
    "ActiveStorage::TransformJob" => "storage_analysis",
    "ActiveStorage::PreviewImageJob" => "storage_analysis",
    "ActiveStorage::MirrorJob" => "default",
    "Turbo::Streams::BroadcastJob" => "default",
    "Turbo::Streams::ActionBroadcastJob" => "default",
    "Turbo::Streams::BroadcastStreamJob" => "default",
    "ActionMailbox::IncinerationJob" => "mailbox_incinerate",
    "ActionMailbox::RoutingJob" => "mailbox_routing"
  }.freeze

  def queues_at_boot(env)
    output, status = boot_app(PRINT_QUEUES, env)
    assert status.success?, output
    output.lines(chomp: true).filter_map { |line| line.split("=", 2) if line.include?("=") }.to_h
  end

  { "x" => "x", nil => "notset" }.each do |project, prefix|
    test "BGJ-013 framework jobs are on polled queues with COMPOSE_PROJECT_NAME=#{project.inspect}" do
      queues = queues_at_boot("COMPOSE_PROJECT_NAME" => project)
      polled = queues.fetch("polled").split(",")
      EXPECTED.each do |job, purpose|
        assert_equal "#{prefix}_#{purpose}", queues.fetch(job), job
        assert_includes polled, queues.fetch(job), job
      end
    end
  end

  test "BGJ-013 a job without its own queue goes to the installation's _default queue" do
    output, status = boot_app("puts Class.new(ActiveJob::Base).new.queue_name", "COMPOSE_PROJECT_NAME" => "x")
    assert status.success?, output
    assert_equal "x_default", output.lines(chomp: true).last
  end
end
