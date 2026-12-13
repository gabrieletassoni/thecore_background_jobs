# Self-contained: needs neither the dummy app nor a database (ruby -Itest test/concern_thecore_settings_test.rb),
# and also runs inside bin/test, where the app may boot after this file is loaded: the counting
# Schedules.sync! is installed in setup, not at load time.
require "minitest/autorun"
require "active_support"
require "active_support/concern"
require "active_support/core_ext/object/blank"
require "active_support/core_ext/string/inflections"

require File.expand_path("../lib/thecore_background_jobs/schedules", __dir__)
load File.expand_path("../config/initializers/concern_thecore_settings.rb", __dir__)

class ConcernThecoreSettingsTest < Minitest::Test
  # Just enough of an Active Record model to record the callback the concern registers.
  class FakeSetting
    class << self
      attr_reader :after_commit_callbacks

      def after_commit(name, **options) = (@after_commit_callbacks ||= []) << [name, options]
    end

    attr_accessor :ns, :key, :ns_previously_was, :key_previously_was

    include ThecoreBackgroundSettingsConcern

    def initialize(ns, key, was: [ns, key])
      @ns, @key = ns, key
      @ns_previously_was, @key_previously_was = was
    end

    def commit = self.class.after_commit_callbacks.each { |name, _| send(name) }
  end

  def setup
    @syncs = 0
    counter = self
    @original = ThecoreBackgroundJobs::Schedules.method(:sync!)
    ThecoreBackgroundJobs::Schedules.define_singleton_method(:sync!) { counter.instance_variable_set(:@syncs, counter.instance_variable_get(:@syncs) + 1) }
  end

  def teardown
    ThecoreBackgroundJobs::Schedules.define_singleton_method(:sync!, @original)
  end

  # Test names start with the inventory id (thecore ADR 0013). A callback is lifecycle, not API:
  # model_driven_api's a[methods] must never reach it (private ticket 6314).
  def test_reload_schedules_is_private
    assert FakeSetting.private_method_defined?(:reload_schedules)
    refute FakeSetting.public_method_defined?(:reload_schedules)
  end

  def test_BGJ_022_it_runs_after_every_commit # rubocop:disable Naming/MethodName
    assert_equal [[:reload_schedules, {}]], FakeSetting.after_commit_callbacks
  end

  def test_BGJ_022_committing_a_cron_for_setting_syncs_the_schedules # rubocop:disable Naming/MethodName
    FakeSetting.new("schedules", "cron_for_import_all_job").commit
    assert_equal 1, @syncs
  end

  def test_BGJ_022_renaming_a_cron_for_setting_away_syncs_too # rubocop:disable Naming/MethodName
    FakeSetting.new("schedules", "import_all", was: %w[schedules cron_for_import_all_job]).commit
    assert_equal 1, @syncs
  end

  def test_BGJ_022_other_settings_do_not # rubocop:disable Naming/MethodName
    FakeSetting.new("smtp", "cron_for_x").commit
    FakeSetting.new("schedules", "long_term_stocks_days").commit
    assert_equal 0, @syncs
  end
end
