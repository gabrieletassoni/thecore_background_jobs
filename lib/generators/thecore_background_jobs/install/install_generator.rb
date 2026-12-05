require "rails/generators"

module ThecoreBackgroundJobs
  module Generators
    # `bin/rails generate thecore_background_jobs:install`: writes the host's bin/jobs, Solid Queue's
    # standard script, which the worker container runs (one per installation, thecore ADR 0017), and
    # turns the first-boot Redis import off in its test environment.
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Creates bin/jobs, the Solid Queue worker command the worker container runs, and turns the " \
           "first-boot Redis import off in the test environment."

      def create_bin_jobs
        template "jobs", "bin/jobs"
        chmod "bin/jobs", 0o755, verbose: false
      end

      # The test boots must never move the development Redis's jobs into the test database. Written
      # once (Thor skips text already there); a host without config/environments/test.rb is left alone.
      def turn_off_redis_import_in_tests
        return unless File.exist?(File.join(destination_root, "config/environments/test.rb"))

        inject_into_file "config/environments/test.rb", after: "Rails.application.configure do\n" do
          "  # No first-boot Redis import in tests (thecore_background_jobs).\n" \
            "  config.thecore_background_jobs.redis_import_at_boot = false\n"
        end
      end
    end
  end
end
