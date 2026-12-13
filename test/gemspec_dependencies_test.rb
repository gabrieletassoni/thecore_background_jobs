# Self-contained: needs neither the dummy app nor a database.
#   ruby -Itest test/gemspec_dependencies_test.rb
require "minitest/autorun"
require "rubygems"

# Sidekiq left in one step (thecore ADR 0017): no Sidekiq gem in the dependencies, and nothing the
# gem ships names it, so no host can still be using it through this gem.
class GemspecDependenciesTest < Minitest::Test
  ROOT = File.expand_path("..", __dir__)
  SPEC = Dir.chdir(ROOT) { Gem::Specification.load(File.join(ROOT, "thecore_background_jobs.gemspec")) }

  def dependency_names = SPEC.runtime_dependencies.map(&:name)

  def test_no_sidekiq_gem_is_a_dependency
    %w[sidekiq sidekiq-scheduler sidekiq-failures redis-namespace redis].each do |name|
      refute_includes dependency_names, name
    end
  end

  def test_solid_queue_1_7_and_thecore_settings_are_declared
    solid_queue = SPEC.runtime_dependencies.find { |d| d.name == "solid_queue" }
    assert solid_queue.requirement.satisfied_by?(Gem::Version.new("1.7.2"))
    refute solid_queue.requirement.satisfied_by?(Gem::Version.new("2.0.0"))
    assert_includes dependency_names, "thecore_settings"
  end

  # The exceptions, each named: config/routes.rb redirects the previous monitor's path to the jobs
  # monitor, and the first-boot Redis import reads what Sidekiq left in Redis (its key layout, its
  # ActiveJob wrapper's class names, the host's sidekiq.yml), with redis-client, never the gem.
  ALLOWED_MENTIONS = {
    "config/routes.rb" => "/sidekiq(/*path)",
    "lib/thecore_background_jobs/redis_import.rb" => :whole_file
  }.freeze

  def test_no_shipped_file_mentions_sidekiq
    offenders = SPEC.files.select do |f|
      path = File.join(ROOT, f)
      next false unless File.file?(path)
      next false if ALLOWED_MENTIONS[f] == :whole_file

      File.read(path).sub(ALLOWED_MENTIONS.fetch(f, ""), "").match?(/sidekiq/i)
    end
    assert_empty offenders
  end

  def test_the_redis_import_reads_redis_with_redis_client_only
    assert_includes dependency_names, "redis-client"
    import = File.read(File.join(ROOT, "lib/thecore_background_jobs/redis_import.rb"))
    assert_empty import.scan(/^\s*require\s+["']([^"']+)["']/).flatten - %w[erb json yaml redis-client]
    refute_match(/\bSidekiq(::|\.)\w/, import.gsub(/"[^"]*"|#.*$/, ""), "no Sidekiq constant in code, only in strings and comments")
  end

  # The ATOM CI line's Rails line (thecore ADR 0012) and the MIT licence every thecore_* ATOM
  # declares (thecore ADR 0015, thecore_background_jobs#4).
  def test_rails_8_1_only_and_the_mit_licence_with_its_file
    rails = SPEC.runtime_dependencies.find { |d| d.name == "rails" }
    assert rails.requirement.satisfied_by?(Gem::Version.new("8.1.0"))
    refute rails.requirement.satisfied_by?(Gem::Version.new("8.0.4"))
    refute rails.requirement.satisfied_by?(Gem::Version.new("8.2.0"))
    assert_equal ["MIT"], SPEC.licenses
    assert_includes SPEC.files, "LICENSE"
  end

  def test_the_solid_queue_migration_and_worker_configuration_ship_with_the_gem
    assert_includes SPEC.files, "db/migrate/20261204000001_create_solid_queue_tables.rb"
    assert_includes SPEC.files, "config/solid_queue/queue.yml"
    assert_includes SPEC.files, "config/solid_queue/recurring.yml"
  end

  # Test names start with the inventory id (thecore ADR 0013), upper case included.
  def test_BGJ_009_warden_which_admin_constraint_reads_is_a_runtime_dependency # rubocop:disable Naming/MethodName
    assert_includes dependency_names, "warden"
  end

  def test_BGJ_037_no_cancan_abilities_ship # rubocop:disable Naming/MethodName
    refute File.exist?(File.join(ROOT, "config/initializers/abilities.rb"))
    refute_includes dependency_names, "cancancan"
  end
end
