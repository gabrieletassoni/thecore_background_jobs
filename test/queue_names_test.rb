# frozen_string_literal: true

require 'test_helper'

# BGJ-011, BGJ-012, BGJ-014: the queue names of an installation.
class QueueNamesTest < ActiveSupport::TestCase
  # A Workspace's shell sets it, and the other tests compare with it: put back what was there (nil unsets).
  setup { @compose_project_name = ENV.fetch('COMPOSE_PROJECT_NAME', nil) }
  teardown { ENV['COMPOSE_PROJECT_NAME'] = @compose_project_name }

  test 'BGJ-011 a queue is <COMPOSE_PROJECT_NAME>_<purpose>, read at each call, notset when blank' do
    { 'acme' => 'acme_default', 'ACME' => 'ACME_default', 'my-app' => 'my-app_default',
      '' => 'notset_default', '   ' => 'notset_default' }.each do |project, expected|
      ENV['COMPOSE_PROJECT_NAME'] = project
      assert_equal expected, ThecoreBackgroundJobs.queue_name(:default), project.inspect
    end
    ENV.delete('COMPOSE_PROJECT_NAME')
    assert_equal 'notset_default', ThecoreBackgroundJobs.queue_name(:default)
  end

  test 'BGJ-012 the six queues of the installation, in order' do
    ENV['COMPOSE_PROJECT_NAME'] = 'acme'

    assert_equal %w[acme_default acme_mailers acme_storage_analysis acme_storage_purge acme_mailbox_incinerate
                    acme_mailbox_routing], ThecoreBackgroundJobs.queue_names
  end

  test 'BGJ-014 the literal default queue is not one the worker polls' do
    assert_not_includes ThecoreBackgroundJobs.queue_names, 'default'
  end
end
