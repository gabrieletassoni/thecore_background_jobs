# frozen_string_literal: true

require 'test_helper'
require 'warden'

# The jobs monitor has no HTTP basic auth (BGJ-004): an Authorization header changes nothing.
class JobsMonitorBasicAuthTest < ActionDispatch::IntegrationTest
  include Warden::Test::Helpers

  MonitorUser = Struct.new(:admin) do
    def admin? = admin
  end

  teardown { Warden.test_reset! }

  test 'BGJ-004 an Authorization: Basic header changes nothing' do
    basic = { 'HTTP_AUTHORIZATION' => "Basic #{Base64.strict_encode64('x:y')}" }
    get '/jobs', env: basic
    assert_response :not_found
    login_as(MonitorUser.new(true), scope: :user, store: false)
    get '/jobs', env: basic
    follow_redirect!(env: basic) while response.redirect?
    assert_response :success
  end
end
