source "https://rubygems.org"
git_source(:github) { |repo| "https://github.com/#{repo}.git" }

# Specify your gem's dependencies in thecore_background_jobs.gemspec.
gemspec

# The Rails line this suite runs on: Rails 8.1, like every release/3 host (thecore#41).
gem "rails", "~> 8.1", ">= 8.1.4.1"
gem "minitest", "~> 5.25"

# PostgreSQL only, never SQLite: Solid Queue's tables live in the app's own PostgreSQL database.
gem "pg"

# Start debugger with binding.b [https://github.com/ruby/debug]
# gem "debug", ">= 1.0.0"

# config/initializers/abilities.rb needs CanCan, which hosts get from thecore_backend_commons.
gem "cancancan"

# The jobs monitor's admin constraint reads the signed-in user from Warden, as Devise leaves it in
# the hosts (thecore_auth_commons); the dummy app runs Warden's middleware the same way.
gem "warden"

# Mission Control - Jobs needs an asset pipeline; the hosts run Sprockets (RailsAdmin).
gem "sprockets-rails"
