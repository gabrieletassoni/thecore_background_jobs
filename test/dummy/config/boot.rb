# Set up gems listed in the Gemfile.
ENV["BUNDLE_GEMFILE"] ||= File.expand_path("../../../Gemfile", __dir__)

require "bundler/setup" if File.exist?(ENV["BUNDLE_GEMFILE"])
$LOAD_PATH.unshift File.expand_path("../../../lib", __dir__)

# DATABASE_URL overrides database.yml, and the devcontainer points it at the host app's dev
# database, which this dummy app's migrations must never touch: keep its server and credentials,
# but always use this gem's own database (THECORE_BG_JOBS_TEST_DB in test).
if ENV["DATABASE_URL"].to_s.start_with?("postgres")
  rails_env = ENV.fetch("RAILS_ENV", "development")
  name = rails_env == "test" ? ENV.fetch("THECORE_BG_JOBS_TEST_DB", "thecore_background_jobs_test") : "thecore_background_jobs_#{rails_env}"
  ENV["DATABASE_URL"] = ENV["DATABASE_URL"].sub(%r{/[^/?]*(?=\?|\z)}, "/#{name}")
end
