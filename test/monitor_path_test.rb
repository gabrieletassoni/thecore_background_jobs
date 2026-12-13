# frozen_string_literal: true

require 'test_helper'

# Where the jobs monitor lives (BGJ-007).
class MonitorPathTest < ActiveSupport::TestCase
  test 'BGJ-007 the monitor path is /jobs' do
    assert_equal '/jobs', ThecoreBackgroundJobs.monitor_path
  end

  test 'BGJ-007 the monitor lives under RAILS_RELATIVE_URL_ROOT' do
    { nil => '/jobs', '' => '/jobs', '/' => '/jobs', '/app' => '/app/jobs',
      '/app/' => '/app/jobs' }.each do |root, path|
      root.nil? ? ENV.delete('RAILS_RELATIVE_URL_ROOT') : ENV['RAILS_RELATIVE_URL_ROOT'] = root
      assert_equal path, ThecoreBackgroundJobs.monitor_path, root.inspect
    end
  ensure
    ENV.delete('RAILS_RELATIVE_URL_ROOT')
  end
end
