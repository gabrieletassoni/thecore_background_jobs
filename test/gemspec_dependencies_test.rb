# Self-contained: needs neither the dummy app nor a database.
#   ruby -Itest test/gemspec_dependencies_test.rb
require "minitest/autorun"
require "rubygems"

# Keeps every host app on the same Sidekiq (private ticket 6511): sidekiq 7.3.10 is the first 7.3 that
# locks connection_pool below 3, whose 3.0 broke the positional API. With only "~> 7.0", a host's
# `bundle update --all` picked connection_pool 3 and so stayed on sidekiq 7.3.9, while the others
# resolved 7.3.10 with connection_pool 2.5.
class GemspecDependenciesTest < Minitest::Test
  SPEC = Gem::Specification.load(File.expand_path("../thecore_background_jobs.gemspec", __dir__))

  def sidekiq_requirement
    SPEC.runtime_dependencies.find { |d| d.name == "sidekiq" }.requirement
  end

  def test_sidekiq_floor_is_7_3_10
    refute sidekiq_requirement.satisfied_by?(Gem::Version.new("7.3.9"))
    assert sidekiq_requirement.satisfied_by?(Gem::Version.new("7.3.10"))
  end

  def test_sidekiq_stays_on_major_7
    refute sidekiq_requirement.satisfied_by?(Gem::Version.new("8.0.0"))
  end
end
