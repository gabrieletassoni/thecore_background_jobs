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

  test "writes an executable bin/jobs that starts Solid Queue on the host's environment" do
    run_generator

    assert_file "bin/jobs", BIN_JOBS
    assert File.executable?(File.join(destination_root, "bin/jobs")), "bin/jobs must be executable"
  end

  test "the dummy app's bin/jobs is what the generator writes" do
    assert_equal BIN_JOBS, File.read(File.expand_path("../dummy/bin/jobs", __dir__))
  end
end
