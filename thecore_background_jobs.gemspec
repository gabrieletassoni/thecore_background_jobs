$:.push File.expand_path("lib", __dir__)

require_relative "lib/thecore_background_jobs/version"

Gem::Specification.new do |spec|
  spec.name        = "thecore_background_jobs"
  spec.version     = ThecoreBackgroundJobs::VERSION
  spec.authors     = ["Gabriele Tassoni"]
  spec.email       = ["g.tassoni@bancolini.com"]
  spec.homepage    = "https://github.com/gabrieletassoni/thecore_background_jobs"
  spec.summary     = "Background workers for Thecore"
  spec.description = "Adds Background workers functionality and management to Thecore."
  spec.license     = "MIT"
  
  # Prevent pushing this gem to RubyGems.org. To allow pushes either set the "allowed_push_host"
  # to allow pushing to a single host or delete this section to allow pushing to any host.
  spec.metadata["allowed_push_host"] = "https://rubygems.org"

  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = "https://github.com/gabrieletassoni/thecore_background_jobs"
  spec.metadata["changelog_uri"] = "https://github.com/gabrieletassoni/thecore_background_jobs/blob/master/CHANGELOG.md"

  spec.files = Dir.chdir(File.expand_path(__dir__)) do
    Dir["{app,config,db,lib}/**/*", "LICENSE", "Rakefile", "README.md"]
  end

  # The Rails line of the ATOM CI line atom-ci/v3 (thecore ADR 0012): the only line this gem is
  # tested on. The upper bound stays because ATOMs commit no Gemfile.lock.
  spec.add_dependency "rails", ">= 8.1", "< 8.2"
  # Solid Queue runs every job in the app's own PostgreSQL database (thecore ADR 0017).
  spec.add_dependency "solid_queue", "~> 1.7", ">= 1.7.2"
  # The jobs monitor at /jobs, admins only (replaces the Sidekiq web UI; MIT licence).
  spec.add_dependency "mission_control-jobs", "~> 1.3", ">= 1.3.1"
  # Cron schedules live in ThecoreSettings (ns "schedules"), and the gem adds a concern to its Setting.
  spec.add_dependency "thecore_settings", "~> 3.1"
  # Read-only access to the old Sidekiq Redis by the first-boot import (RedisImport); MIT licence.
  spec.add_dependency "redis-client", "~> 0.23"
  # config/initializers/abilities.rb defines Abilities::ThecoreBackgroundJobs on CanCan::Ability
  # (hosts merge every Abilities class; thecore_backend_commons). MIT licence.
  spec.add_dependency "cancancan", "~> 3.4"
end
