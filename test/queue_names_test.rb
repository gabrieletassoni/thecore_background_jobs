# frozen_string_literal: true

require 'test_helper'

# BGJ-011, BGJ-012, BGJ-014: the queue names of an installation.
class QueueNamesTest < ActiveSupport::TestCase
  teardown { ENV.delete('COMPOSE_PROJECT_NAME') }

  test 'BGJ-011 a queue is <COMPOSE_PROJECT_NAME>_<purpose>, read at each call, notset when blank' do
    { 'imas' => 'imas_default', 'IMAS' => 'IMAS_default', 'my-app' => 'my-app_default',
      '' => 'notset_default', '   ' => 'notset_default' }.each do |project, expected|
      ENV['COMPOSE_PROJECT_NAME'] = project
      assert_equal expected, ThecoreBackgroundJobs.queue_name(:default), project.inspect
    end
    ENV.delete('COMPOSE_PROJECT_NAME')
    assert_equal 'notset_default', ThecoreBackgroundJobs.queue_name(:default)
  end

  test 'BGJ-012 the six queues of the installation, in order' do
    ENV['COMPOSE_PROJECT_NAME'] = 'imas'

    assert_equal %w[imas_default imas_mailers imas_storage_analysis imas_storage_purge imas_mailbox_incinerate
                    imas_mailbox_routing], ThecoreBackgroundJobs.queue_names
  end

  test 'BGJ-014 the literal default queue is not one the worker polls' do
    assert_not_includes ThecoreBackgroundJobs.queue_names, 'default'
  end
end
