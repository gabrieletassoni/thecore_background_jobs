# Changelog

## [Unreleased]

Solid Queue replaces Sidekiq in one step (thecore ADR 0017, thecore_background_jobs#6). Nothing changes for operators once the host is updated, but **host code has to adapt**: release together with the `thecore_backend_commons` version that stops imposing `:sidekiq` and drops its `JobFailurePolicy`/`DiscardedJobLogger` (thecore_backend_commons#10).

### Changed
- Every job runs on Solid Queue 1.7 in the app's own PostgreSQL database: production `queue_adapter = :solid_queue` is set here (moved from `thecore_backend_commons`); development stays `:async`, test `:test`. The gem's migration creates the `solid_queue_*` tables, so `db:migrate` is enough (no `database.yml` change). Finished jobs are deleted at once (`preserve_finished_jobs: false`).
- The worker runs `bin/jobs` (Solid Queue's standard script, one worker container per installation, no Puma plugin). Its configuration ships here: `config/solid_queue/queue.yml` (one dispatcher, one worker polling `<COMPOSE_PROJECT_NAME>_default`, `_mailers`, `_storage_analysis`, `_storage_purge`, `_mailbox_incinerate`, `_mailbox_routing` every second, one scheduler for dynamic tasks) and an empty `recurring.yml`, unless the host has its own `config/queue.yml` / `config/recurring.yml` or sets `SOLID_QUEUE_CONFIG` / `SOLID_QUEUE_RECURRING_SCHEDULE`.
- The failure policy moved here from `thecore_backend_commons` (`docs/adr/0001-failed-jobs-recorded-not-retried.md`): `ThecoreBackgroundJobs::JobFailurePolicy` (same `THECORE_JOB_RETRIES` / `THECORE_FAILED_JOBS_KEPT`, same refusal to boot on invalid values) and `ThecoreBackgroundJobs::DiscardedJobLogger`. Every ActiveJob job (mail jobs and the ATOMs' jobs included) that finally fails is passed to the failure hook, `ThecoreBackgroundJobs.on_job_failure(handler)`, as a `ThecoreBackgroundJobs::JobFailure` (name or `Mailer#action`, queue, job id, GlobalIDs, error; never the arguments), then re-raised. Jobs killed with their worker are reported too. Only the latest `THECORE_FAILED_JOBS_KEPT` failed executions are kept; `THECORE_JOB_RETRIES > 0` adds one global `retry_on`.
- `thecore_settings` is declared as a dependency (the gem already used it).
- Cron schedules (thecore_background_jobs#7): the `ThecoreSettings` `cron_for_<job_name>` (ns `schedules`) are the only place a schedule lives. At boot, and after every committed create, update or destroy of one, `ThecoreBackgroundJobs::Schedules.sync!` makes each non-blank Setting a Solid Queue dynamic recurring task keyed by the job's class name, on the installation's `_default` queue; a changed cron is unscheduled and scheduled again (Solid Queue doesn't see a task edited in place), so the running worker picks it up within 5 s, no restart. Six-field crons (with seconds) keep working, in UTC. **A blank (or deleted) Setting switches its job off**: it is no longer recreated from `sidekiq.yml`. A Setting naming a job class that doesn't exist only logs a warning, a cron that doesn't parse logs an error and leaves the job off, other keys in `schedules` are ignored, and dynamic tasks no Setting asks for are removed. Defaults come from the hosts' seeds; code sets a schedule with `ThecoreBackgroundJobs::Schedules.write(job_class_name, cron)`. The Setting callback `reload_schedules` stays private and now runs `after_commit`.

### Added
- The jobs monitor (thecore_background_jobs#9): Mission Control – Jobs 1.3 (MIT) at `ThecoreBackgroundJobs.monitor_path` (`/jobs` under `RAILS_RELATIVE_URL_ROOT`), where admins see queues, workers, recurring tasks and failed jobs, and retry or discard them. Admins only, the rule `/sidekiq` had: `ThecoreBackgroundJobs::AdminConstraint` (a Warden/Devise `:user` with `admin?`) on the route, checked again by its base controller `ThecoreBackgroundJobs::MonitorController` (non-admins: 404 from the router, 403 from the controller); Mission Control's HTTP basic auth is off. It always reads Solid Queue. `/sidekiq` and its sub-paths redirect there (301). The host needs an asset pipeline (Sprockets, as with RailsAdmin) and importmap (a dependency of Mission Control).

### Removed (breaking for host code)
- `sidekiq`, `sidekiq-scheduler`, `sidekiq-failures` and `redis-namespace` are no longer dependencies, and the Sidekiq Web UI at `/sidekiq` is gone (replaced by the jobs monitor at `/jobs`, see Added). A host must remove from its code: `sidekiq*` gems in its `Gemfile`, `config/sidekiq.yml`, `config/initializers/sidekiq.rb` (death handlers: register them with `ThecoreBackgroundJobs.on_job_failure`, which passes a `JobFailure`, not a Sidekiq job hash), every `sidekiq_options` in its jobs, native Sidekiq workers (`include Sidekiq::Worker`/`Sidekiq::Job`, to become ActiveJob jobs), and in its compose the worker's `sidekiq` command and `sidekiqmon` healthcheck (to `bin/jobs`).
- `DemoWorker` is deleted.
- `ThecoreBackgroundJobs.update_cron_schedules` is gone: `ThecoreBackgroundJobs::Schedules.sync!` replaces it.

## [3.0.13] - 2026-12-04

### Changed
- `sidekiq` is required as `~> 7.3, >= 7.3.10` (was `~> 7.0`), private ticket 6511: 7.3.10 is the first 7.3 that locks `connection_pool` below 3. With the old range a host's `bundle update --all` could pick `connection_pool` 3 and stay on sidekiq 7.3.9, while other hosts resolved 7.3.10 with `connection_pool` 2.5. Test: `test/gemspec_dependencies_test.rb`.

## [3.0.12] - 2026-11-26

### Security
- `ThecoreSettings::Setting#reload_schedules` (the `after_save` that reloads the Sidekiq cron schedules) is `private` (private ticket 6314): a callback is lifecycle, not API, and the API's `a[methods]` could call it. It still fires on save as before. Test: `test/concern_thecore_settings_test.rb`.
