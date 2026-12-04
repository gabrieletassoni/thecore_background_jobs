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

  # The one exception: config/routes.rb redirects the previous monitor's path to the jobs monitor.
  LEGACY_MONITOR_ROUTE = "/sidekiq(/*path)".freeze

  def test_no_shipped_file_mentions_sidekiq
    offenders = SPEC.files.select do |f|
      path = File.join(ROOT, f)
      File.file?(path) && File.read(path).sub(f == "config/routes.rb" ? LEGACY_MONITOR_ROUTE : "", "").match?(/sidekiq/i)
    end
    assert_empty offenders
  end

  def test_the_solid_queue_migration_and_worker_configuration_ship_with_the_gem
    assert_includes SPEC.files, "db/migrate/20261204000001_create_solid_queue_tables.rb"
    assert_includes SPEC.files, "config/solid_queue/queue.yml"
    assert_includes SPEC.files, "config/solid_queue/recurring.yml"
  end
end
