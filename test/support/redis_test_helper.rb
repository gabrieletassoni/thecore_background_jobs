require "redis-client"
require "securerandom"

# For the tests of the first-boot Redis import: a real Redis, on a database index of its own
# (THECORE_BG_JOBS_TEST_REDIS_URL, default the devcontainer's Redis host or localhost, database 13),
# flushed before and after each test. The payloads are written the way Sidekiq 7.3 writes them
# (Sidekiq::Client#atomic_push and the ActiveJob adapter's JobWrapper), so the importer is tested
# against the layout it will find in the installations' Redis.
module RedisTestHelper
  def redis_url = ENV.fetch("THECORE_BG_JOBS_TEST_REDIS_URL")

  def redis
    @redis ||= RedisClient.new(url: redis_url)
  end

  def setup
    super
    redis.call("FLUSHDB")
  end

  def teardown
    redis.call("FLUSHDB")
    redis.close
    super
  end

  # An ActiveJob job as Sidekiq's ActiveJob adapter pushes it: on its queue's list, or, with +at+,
  # in the schedule sorted set scored by the epoch it runs at.
  def push_active_job(job, at: nil, wrapper: "Sidekiq::ActiveJob::Wrapper")
    job.scheduled_at = at
    push_payload({ "class" => wrapper, "wrapped" => job.class.name, "queue" => job.queue_name,
                   "args" => [job.serialize] }, at: at)
  end

  # A native worker's payload (include Sidekiq::Worker): its class and positional arguments.
  def push_native(class_name, args, queue:, at: nil)
    push_payload({ "class" => class_name, "queue" => queue, "args" => args }, at: at)
  end

  def push_payload(payload, at: nil)
    payload = payload.merge("retry" => false, "jid" => SecureRandom.hex(12), "created_at" => Time.now.to_f)
    if at
      redis.call("ZADD", "schedule", at.to_f.to_s, JSON.generate(payload))
    else
      payload["enqueued_at"] = Time.now.to_f
      redis.call("SADD", "queues", payload["queue"])
      redis.call("LPUSH", "queue:#{payload["queue"]}", JSON.generate(payload))
    end
    payload
  end

  def queue_length(queue) = redis.call("LLEN", "queue:#{queue}")

  def scheduled_count = redis.call("ZCARD", "schedule")

  # sidekiq-scheduler's schedules hash: job name -> JSON config.
  def redis_schedule(name, config)
    redis.call("HSET", "schedules", name, JSON.generate(config))
  end
end
