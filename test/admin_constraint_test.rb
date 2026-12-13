# frozen_string_literal: true

require 'test_helper'

# BGJ-001: who may open the jobs monitor, the constraint alone.
class AdminConstraintTest < ActiveSupport::TestCase
  AdminUser = Struct.new(:admin) do
    def admin? = admin
  end

  # Warden's proxy as far as the constraint uses it: the user of each scope.
  FakeWarden = Struct.new(:users) do
    def authenticate(scope:) = users[scope]
  end

  test 'BGJ-001 only a :user whose admin? is truthy opens the monitor, always a boolean' do
    {
      AdminUser.new(true) => true, AdminUser.new('yes') => true, AdminUser.new(false) => false,
      AdminUser.new(nil) => false, Object.new => false, nil => false
    }.each do |user, expected|
      assert_same expected, matches?(user: user), user.inspect
    end
  end

  test 'BGJ-001 no Warden in the env, or an admin signed in only under :admin, is refused' do
    assert_same false, ThecoreBackgroundJobs::AdminConstraint.matches?(request({}))
    assert_same false, matches?(admin: AdminUser.new(true))
  end

  private

  def matches?(**users)
    ThecoreBackgroundJobs::AdminConstraint.matches?(request('warden' => FakeWarden.new(users)))
  end

  def request(env)
    ActionDispatch::Request.new(Rack::MockRequest.env_for('/jobs').merge(env))
  end
end
