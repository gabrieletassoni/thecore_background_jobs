# No Redis in the tests (no Redis service on the ATOM CI line, thecore#43): in the test environment
# every RedisClient is a FakeRedisClient (test/support/fake_redis_client.rb), in the test process and
# in every dummy app a test boots, so the first-boot Redis import at boot reads the test's fake data.
if Rails.env.test?
  require File.expand_path("../../../support/fake_redis_client", __dir__)
  FakeRedisClient.install!
end
