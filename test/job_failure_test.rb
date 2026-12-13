# frozen_string_literal: true

require 'test_helper'

# ThecoreBackgroundJobs::JobFailure, what failure handlers receive (BGJ-019).
class JobFailureTest < ActiveSupport::TestCase
  test 'BGJ-019 the error message in a failure is cut at 500 characters' do
    failure = ThecoreBackgroundJobs::JobFailure.new(job_name: 'X', queue: 'q', job_id: '1', global_ids: [],
                                                    error: RuntimeError.new('e' * 1000))

    assert_equal 500, failure.error_message.size
    assert failure.error_message.start_with?('RuntimeError: eee')
  end
end
