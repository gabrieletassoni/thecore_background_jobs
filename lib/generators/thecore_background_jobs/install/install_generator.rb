require "rails/generators"

module ThecoreBackgroundJobs
  module Generators
    # `bin/rails generate thecore_background_jobs:install`: writes the host's bin/jobs, Solid Queue's
    # standard script, which the worker container runs (one per installation, thecore ADR 0017).
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Creates bin/jobs, the Solid Queue worker command the worker container runs."

      def create_bin_jobs
        template "jobs", "bin/jobs"
        chmod "bin/jobs", 0o755, verbose: false
      end
    end
  end
end
