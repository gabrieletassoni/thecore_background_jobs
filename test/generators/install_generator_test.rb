require "test_helper"
require "rails/generators/test_case"
require "generators/thecore_background_jobs/install/install_generator"

# `bin/rails generate thecore_background_jobs:install` writes the host's bin/jobs, the worker
# container's command (thecore ADR 0017).
class InstallGeneratorTest < Rails::Generators::TestCase
  tests ThecoreBackgroundJobs::Generators::InstallGenerator
  destination File.expand_path("../../tmp/generators", __dir__)
  setup :prepare_destination

  BIN_JOBS = <<~RUBY.freeze
    #!/usr/bin/env ruby
    # The worker's command, as in every Thecore host (Solid Queue's standard bin/jobs): the queues and
    # processes come from thecore_background_jobs' config/solid_queue/queue.yml.
    require_relative "../config/environment"
    require "solid_queue/cli"

    SolidQueue::Cli.start(ARGV)
  RUBY

  test "BGJ-029 writes an executable bin/jobs that starts Solid Queue on the host's environment" do
    run_generator

    assert_file "bin/jobs", BIN_JOBS
    assert File.executable?(File.join(destination_root, "bin/jobs")), "bin/jobs must be executable"
  end

  TEST_ENV = <<~RUBY.freeze
    Rails.application.configure do
      config.cache_classes = true
    end
  RUBY

  def write_test_env
    path = File.join(destination_root, "config/environments/test.rb")
    FileUtils.mkdir_p(File.dirname(path))
    File.write(path, TEST_ENV)
  end

  test "BGJ-029 turns the first-boot Redis import off in the host's test environment, once" do
    write_test_env

    run_generator
    run_generator

    assert_file "config/environments/test.rb" do |content|
      assert_equal 1, content.scan("config.thecore_background_jobs.redis_import_at_boot = false").size
      assert_match(/\ARails\.application\.configure do\n.*redis_import_at_boot = false\n.*config\.cache_classes = true\nend\n\z/m, content)
    end
  end

  test "BGJ-029 without a test environment file it only writes bin/jobs" do
    run_generator

    assert_file "bin/jobs"
    assert_no_file "config/environments/test.rb"
  end

  test "BGJ-029 the dummy app's bin/jobs is what the generator writes" do
    assert_equal BIN_JOBS, File.read(File.expand_path("../dummy/bin/jobs", __dir__))
  end
end
