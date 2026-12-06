require "json"
require "redis-client"

# A stand-in for redis-client's RedisClient, for the tests of the first-boot Redis import: there is
# no Redis on the ATOM CI line (thecore#43, "No Redis on the line"). It answers the commands the
# importer and its tests send, the way Redis 7 answers them under RESP3 (redis-client's default):
# WITHSCORES in [member, score] pairs, HGETALL as a Hash. Any other command raises, so a new command
# in the importer needs its fake here first.
#
# The data lives in a JSON file (FakeRedisClient.store, or FAKE_REDIS_STORE in a dummy app the test
# boots), read and written on every command, so the test and the app it boots share one Redis. A
# client of UNREACHABLE_URL raises RedisClient::CannotConnectError, as a Redis that is down does.
class FakeRedisClient
  UNREACHABLE_URL = "redis://unreachable.invalid:6379/13".freeze

  class << self
    attr_writer :store

    def store = @store || ENV["FAKE_REDIS_STORE"].presence

    # Every RedisClient.new of this process builds a FakeRedisClient.
    def install!
      RedisClient.singleton_class.prepend(Module.new do
        def new(*, url: nil, **) = FakeRedisClient.new(url: url)
      end)
    end
  end

  def initialize(url: nil)
    @url = url
  end

  def close = nil

  def call(command, *args)
    raise RedisClient::CannotConnectError, "fake Redis at #{@url} is down" if @url == UNREACHABLE_URL

    data = load
    name = command.to_s.downcase
    raise NotImplementedError, "FakeRedisClient doesn't know #{command}" unless COMMANDS.include?(name)

    result = send("cmd_#{name}", data, *args.map(&:to_s))
    save(data)
    result
  end

  COMMANDS = %w[flushdb del type lpush lrange lrem llen sadd scard zadd zrange zrem zcard hset hgetall hlen].freeze

  private

  def load
    path = self.class.store or raise "FakeRedisClient has no store: set FakeRedisClient.store or FAKE_REDIS_STORE"
    File.exist?(path) && !File.empty?(path) ? JSON.parse(File.read(path)) : {}
  end

  def save(data) = File.write(self.class.store, JSON.generate(data))

  def typed(data, key, type, empty)
    entry = data[key]
    raise RedisClient::CommandError, "WRONGTYPE #{key} is a #{entry["type"]}" if entry && entry["type"] != type

    (data[key] ||= { "type" => type, "value" => empty })["value"]
  end

  # A key whose collection became empty no longer exists, as in Redis.
  def prune(data, key)
    data.delete(key) if data[key] && data[key]["value"].empty?
  end

  def cmd_flushdb(data) = data.clear && "OK"

  def cmd_del(data, *keys) = keys.count { |key| data.delete(key) }

  def cmd_type(data, key) = data.dig(key, "type") || "none"

  def cmd_lpush(data, key, *values)
    list = typed(data, key, "list", [])
    values.each { |value| list.unshift(value) }
    list.size
  end

  def cmd_lrange(data, key, start, stop)
    list = data.dig(key, "value") || []
    list[start.to_i..stop.to_i] || []
  end

  # LREM with a positive count: the first +count+ occurrences from the head.
  def cmd_lrem(data, key, count, value)
    list = data.dig(key, "value") || []
    removed = 0
    list.reject! { |item| item == value && removed < count.to_i && (removed += 1) }
    prune(data, key)
    removed
  end

  def cmd_llen(data, key) = (data.dig(key, "value") || []).size

  def cmd_sadd(data, key, *members)
    set = typed(data, key, "set", [])
    (members - set).uniq.each { |member| set << member }.size
  end

  def cmd_scard(data, key) = (data.dig(key, "value") || []).size

  def cmd_zadd(data, key, *pairs)
    zset = typed(data, key, "zset", {})
    pairs.each_slice(2).count do |score, member|
      added = !zset.key?(member)
      zset[member] = score.to_f
      added
    end
  end

  def cmd_zrange(data, key, start, stop, *options)
    sorted = (data.dig(key, "value") || {}).sort_by { |member, score| [score, member] }
    range = sorted[start.to_i..stop.to_i] || []
    options.map(&:upcase).include?("WITHSCORES") ? range : range.map(&:first)
  end

  def cmd_zrem(data, key, *members)
    zset = data.dig(key, "value") || {}
    removed = members.count { |member| zset.delete(member) }
    prune(data, key)
    removed
  end

  def cmd_zcard(data, key) = (data.dig(key, "value") || {}).size

  def cmd_hset(data, key, *pairs)
    hash = typed(data, key, "hash", {})
    pairs.each_slice(2).count do |field, value|
      added = !hash.key?(field)
      hash[field] = value
      added
    end
  end

  def cmd_hgetall(data, key) = (data.dig(key, "value") || {}).dup

  def cmd_hlen(data, key) = (data.dig(key, "value") || {}).size
end
