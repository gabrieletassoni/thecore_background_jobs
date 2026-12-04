# Changelog

## [3.0.13] - 2026-12-04

### Changed
- `sidekiq` is required as `~> 7.3, >= 7.3.10` (was `~> 7.0`), private ticket 6511: 7.3.10 is the first 7.3 that locks `connection_pool` below 3. With the old range a host's `bundle update --all` could pick `connection_pool` 3 and stay on sidekiq 7.3.9, while other hosts resolved 7.3.10 with `connection_pool` 2.5. Test: `test/gemspec_dependencies_test.rb`.

## [3.0.12] - 2026-11-26

### Security
- `ThecoreSettings::Setting#reload_schedules` (the `after_save` that reloads the Sidekiq cron schedules) is `private` (private ticket 6314): a callback is lifecycle, not API, and the API's `a[methods]` could call it. It still fires on save as before. Test: `test/concern_thecore_settings_test.rb`.
