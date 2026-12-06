# Configure Rails Environment
ENV["RAILS_ENV"] = "test"
# The first-boot Redis import (RedisImport) runs at boot whenever REDIS_URL is set, and the
# devcontainer points it at the host's development Redis: the suite never sees it. Its tests use a
# fake redis-client instead (test/support/redis_test_helper.rb), never a real Redis.
ENV.delete("REDIS_URL")

require_relative "../test/dummy/config/environment"
# PostgreSQL only. The database (THECORE_BG_JOBS_TEST_DB, default thecore_background_jobs_test) is
# created when missing and migrated with every migration the app sees: this gem's Solid Queue tables,
# thecore_settings' and the dummy app's own. No schema.rb: each run builds it from the migrations.
ActiveRecord::Migration.verbose = false
begin
  ActiveRecord::Base.with_connection(&:verify!)
rescue ActiveRecord::NoDatabaseError
  ActiveRecord::Tasks::DatabaseTasks.create(ActiveRecord::Base.connection_db_config)
end
ActiveRecord::MigrationContext.new(Rails.application.paths["db/migrate"].to_a).migrate

require "rails/test_help"

require_relative "support/solid_queue_test_helper"
require_relative "support/redis_test_helper"
require_relative "support/junit_report"
