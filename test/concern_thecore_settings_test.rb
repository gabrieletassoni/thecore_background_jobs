# Self-contained: needs neither the dummy app nor a database (ruby -Itest test/concern_thecore_settings_test.rb),
# and also runs inside bin/test, where the app may boot after this file is loaded: the counting
# update_cron_schedules is installed in setup, not at load time.
require "minitest/autorun"
require "active_support"
require "active_support/concern"
require "active_support/core_ext/object/blank"
require "stringio"

module ThecoreBackgroundJobs
  class << self
    attr_accessor :reloads
  end
end

$stdout = StringIO.new # the initializer announces itself with puts
load File.expand_path("../config/initializers/concern_thecore_settings.rb", __dir__)
$stdout = STDOUT

class ConcernThecoreSettingsTest < Minitest::Test
  # Just enough of an Active Record model to record the callback the concern registers.
  class FakeSetting
    class << self
      attr_reader :after_save_callbacks

      def after_save(name, **options) = (@after_save_callbacks ||= []) << [name, options]
    end

    attr_accessor :ns, :raw

    include ThecoreBackgroundSettingsConcern

    def save = self.class.after_save_callbacks.each { |name, _| send(name) }
  end

  def setup
    ThecoreBackgroundJobs.reloads = 0
    @original = ThecoreBackgroundJobs.method(:update_cron_schedules) if ThecoreBackgroundJobs.respond_to?(:update_cron_schedules)
    ThecoreBackgroundJobs.define_singleton_method(:update_cron_schedules) { self.reloads += 1 }
  end

  def teardown
    ThecoreBackgroundJobs.define_singleton_method(:update_cron_schedules, @original) if @original
  end

  # A callback is lifecycle, not API: model_driven_api's a[methods] must never reach it (private ticket 6314).
  def test_reload_schedules_is_private
    assert FakeSetting.private_method_defined?(:reload_schedules)
    refute FakeSetting.public_method_defined?(:reload_schedules)
  end

  def test_it_is_registered_after_save_when_raw_changes
    assert_equal [[:reload_schedules, {if: :saved_change_to_raw?}]], FakeSetting.after_save_callbacks
  end

  def test_saving_a_schedule_reloads_the_cron_schedules
    setting = FakeSetting.new.tap { |s| s.ns = "schedules"; s.raw = "0 * * * *" }
    setting.save
    assert_equal 1, ThecoreBackgroundJobs.reloads
  end

  def test_saving_any_other_setting_or_a_blank_schedule_does_not
    FakeSetting.new.tap { |s| s.ns = "smtp"; s.raw = "x" }.save
    FakeSetting.new.tap { |s| s.ns = "schedules"; s.raw = "" }.save
    assert_equal 0, ThecoreBackgroundJobs.reloads
  end
end
