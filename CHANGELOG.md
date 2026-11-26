# Changelog

## [3.0.12] - 2026-11-26

### Security
- `ThecoreSettings::Setting#reload_schedules` (the `after_save` that reloads the Sidekiq cron schedules) is `private` (private ticket 6314): a callback is lifecycle, not API, and the API's `a[methods]` could call it. It still fires on save as before. Test: `test/concern_thecore_settings_test.rb`.
