# Changelog

## [3.5.0] - 2026-12-13

Phase B of the ATOM test standard (thecore#43): full behaviour inventory confirmed with the maintainer, every entry covered by an id-named test (coverage floor 95.6 / 85.1). **MyShop hosts: take myshop_models >= 3.9.0 together** (email_setup removed).

### Changed
- A `cron_for_*` Setting with `enabled: false` switches its job off, like a blank cron (#14, BGJ-021).
- `warden` is a declared runtime dependency: the jobs monitor's admin check reads it (#12, BGJ-009).

### Removed
- `ThecoreBackgroundJobs.email_setup` (#15): use thecore_backend_commons' `SmtpConfig.delivery_options`. **myshop_models >= 3.9.0 is required** (its `EmployeeMailer` used it): MyShop hosts update both together.
- `Abilities::ThecoreBackgroundJobs` (it added no rule) and the `cancancan` dependency (#16).

## [3.4.0] - 2026-12-06

### Changed
- On the ATOM CI line `atom-ci/v3` (thecore_background_jobs#10, thecore ADR 0011-0016): lint (rubocop on the shared base, offences frozen in `.rubocop_todo.yml` on 2026-12-06), the Dummy app suite on PostgreSQL with a SimpleCov floor (`.coverage-floor.yml`), brakeman and bundler-audit, the gem SBOM (CycloneDX, attached to this GitHub release with its `.sha256`) and the licence report, at every push, at release and nightly. The suite needs no Redis: the first-boot Redis import is tested against a fake redis-client.
- The gemspec declares `rails >= 8.1, < 8.2` and `cancancan` (which `config/initializers/abilities.rb` always needed; hosts already have it through thecore_backend_commons), and the gem requires it. The Gemfile holds only `gemspec` and the dev/test gems.
- The jobs monitor's base controller calls `protect_from_forgery with: :exception` itself instead of relying on the host's `default_protect_from_forgery` (on in every release/3 host).

### Added
- The MIT licence: `LICENSE` and `spec.license = "MIT"` (thecore_background_jobs#4).
- `docs/BEHAVIOUR_INVENTORY.md`, empty, with the classification of the optional integrations (thecore ADR 0014).

## [3.3.0] - 2026-12-05

### Fixed
- Framework jobs no longer land on the literal `default` queue, which the worker never polls: ActiveStorage's `TransformJob` and `PreviewImageJob` now run on `<COMPOSE_PROJECT_NAME>_storage_analysis` and `MirrorJob` on `_default` (`config.active_storage.queues.transform` / `.preview_image` / `.mirror`), and every job without its own `queue_as` (Turbo's broadcast jobs, always loaded through Mission Control; turbo-rails has no queue setting) gets `ActiveJob::Base.default_queue_name = ThecoreBackgroundJobs.queue_name(:default)`. No new queue names: `QUEUE_PURPOSES` and `config/solid_queue/queue.yml` are unchanged.

## [3.2.0] - 2026-12-05

### Added
- `config.thecore_background_jobs.redis_import_at_boot` (default `true`): set it to `false` and the boot skips the first-boot Redis import (`RedisImport.run!`); `rails thecore_background_jobs:redis_import` still runs it. `bin/rails generate thecore_background_jobs:install` now writes it as `false` into the host's `config/environments/test.rb` (once), so a host's test boots with the development `REDIS_URL` no longer move that Redis's pending jobs into the test database. Hosts already installed run the generator again (keep `bin/jobs`) or add the line by hand.

## [3.1.0] - 2026-12-04

Solid Queue replaces Sidekiq in one step (thecore ADR 0017, thecore_background_jobs#6). Nothing changes for operators once the host is updated, but **host code has to adapt**: release together with the `thecore_backend_commons` version that stops imposing `:sidekiq` and drops its `JobFailurePolicy`/`DiscardedJobLogger` (thecore_backend_commons#10).

### Changed
- Every job runs on Solid Queue 1.7 in the app's own PostgreSQL database: production `queue_adapter = :solid_queue` is set here (moved from `thecore_backend_commons`); development stays `:async`, test `:test`. The gem's migration creates the `solid_queue_*` tables, so `db:migrate` is enough (no `database.yml` change). Finished jobs are deleted at once (`preserve_finished_jobs: false`).
- The worker runs `bin/jobs` (Solid Queue's standard script, one worker container per installation, no Puma plugin), which a host creates once with `bin/rails generate thecore_background_jobs:install` (new generator) and commits. Its configuration ships here: `config/solid_queue/queue.yml` (one dispatcher, one worker polling `<COMPOSE_PROJECT_NAME>_default`, `_mailers`, `_storage_analysis`, `_storage_purge`, `_mailbox_incinerate`, `_mailbox_routing` every second, one scheduler for dynamic tasks) and an empty `recurring.yml`, unless the host has its own `config/queue.yml` / `config/recurring.yml` or sets `SOLID_QUEUE_CONFIG` / `SOLID_QUEUE_RECURRING_SCHEDULE`.
- The failure policy moved here from `thecore_backend_commons` (`docs/adr/0001-failed-jobs-recorded-not-retried.md`): `ThecoreBackgroundJobs::JobFailurePolicy` (same `THECORE_JOB_RETRIES` / `THECORE_FAILED_JOBS_KEPT`, same refusal to boot on invalid values) and `ThecoreBackgroundJobs::DiscardedJobLogger`. Every ActiveJob job (mail jobs and the ATOMs' jobs included) that finally fails is passed to the failure hook, `ThecoreBackgroundJobs.on_job_failure(handler)`, as a `ThecoreBackgroundJobs::JobFailure` (name or `Mailer#action`, queue, job id, GlobalIDs, error; never the arguments), then re-raised. Jobs killed with their worker are reported too. Only the latest `THECORE_FAILED_JOBS_KEPT` failed executions are kept; `THECORE_JOB_RETRIES > 0` adds one global `retry_on`.
- `thecore_settings` is declared as a dependency (the gem already used it).
- Cron schedules (thecore_background_jobs#7): the `ThecoreSettings` `cron_for_<job_name>` (ns `schedules`) are the only place a schedule lives. At boot, and after every committed create, update or destroy of one, `ThecoreBackgroundJobs::Schedules.sync!` makes each non-blank Setting a Solid Queue dynamic recurring task keyed by the job's class name, on the installation's `_default` queue; a changed cron is unscheduled and scheduled again (Solid Queue doesn't see a task edited in place), so the running worker picks it up within 5 s, no restart. Six-field crons (with seconds) keep working, in UTC. **A blank (or deleted) Setting switches its job off**: it is no longer recreated from `sidekiq.yml`. A Setting naming a job class that doesn't exist, or a constant that isn't an ActiveJob job, only logs a warning and leaves it off; the Setting's `enabled` column is ignored, as `update_cron_schedules` ignored it; a cron that doesn't parse logs an error and leaves the job off, other keys in `schedules` are ignored, and dynamic tasks no Setting asks for are removed. Defaults come from the hosts' seeds; code sets a schedule with `ThecoreBackgroundJobs::Schedules.write(job_class_name, cron)`. The Setting callback `reload_schedules` stays private and now runs `after_commit`.

### Added
- The jobs monitor (thecore_background_jobs#9): Mission Control – Jobs 1.3 (MIT) at `ThecoreBackgroundJobs.monitor_path` (`/jobs` under `RAILS_RELATIVE_URL_ROOT`), where admins see queues, workers, recurring tasks and failed jobs, and retry or discard them. Admins only, the rule `/sidekiq` had: `ThecoreBackgroundJobs::AdminConstraint` (a Warden/Devise `:user` with `admin?`) on the route, checked again by its base controller `ThecoreBackgroundJobs::MonitorController` (non-admins: 404 from the router, 403 from the controller); Mission Control's HTTP basic auth is off. It always reads Solid Queue. `/sidekiq` and its sub-paths redirect there (301). The host needs an asset pipeline (Sprockets, as with RailsAdmin) and importmap (a dependency of Mission Control).

- First-boot Redis import (thecore_background_jobs#8): `ThecoreBackgroundJobs::RedisImport.run!`, at boot, so the Cold-start update loses nothing Sidekiq had pending. When `REDIS_URL` is set it reads Redis with `redis-client` (MIT, new dependency; not the Sidekiq gem) and moves the installation's pending jobs (lists `queue:<name>` of exactly `ThecoreBackgroundJobs.queue_names`: another installation's queues in the same Redis are left alone) and its scheduled jobs (`schedule`) to Solid Queue, keeping their time; ActiveJob payloads keep their job id and arguments, native `PrintWorker` / `ImportItemCodesFromXlsWorker` payloads become `PrintJob` / `ImportItemCodesFromXlsJob` (if that job is installed, otherwise they stay in Redis). A payload is deleted from Redis only after its Solid Queue commit, one already in Solid Queue (same job id) is not enqueued again; `retry`, `dead` and `failed` are skipped and their sizes logged. It then writes the effective schedules with `Schedules.write`: sidekiq-scheduler's `schedules` hash (a job switched off in its states gets a blank Setting), or, if Redis has none, the host's `config/sidekiq.yml`; a schedule of `PrintWorker` / `ImportItemCodesFromXlsWorker` is written to `cron_for_print_job` / `cron_for_import_item_codes_from_xls_job`; every other `cron_for_*` Setting is blanked (ACME `ExportTasksJob` stays off); with neither source the Settings are untouched. A summary (jobs per queue, scheduled, left in Redis, skipped, schedules written) goes to the Rails log and, when the host has an `IntegrationLog` model, to an `info` entry. It runs once per installation (marker Setting `thecore_background_jobs.redis_import_done_at`; later boots only read it), under a PostgreSQL advisory lock (backend and worker boot together); an unreachable Redis is logged and retried at the next boot. `rails thecore_background_jobs:redis_import` runs it again. It stays until every installation has run it.

### Removed (breaking for host code)
- `sidekiq`, `sidekiq-scheduler`, `sidekiq-failures` and `redis-namespace` are no longer dependencies, and the Sidekiq Web UI at `/sidekiq` is gone (replaced by the jobs monitor at `/jobs`, see Added). A host must remove from its code: `sidekiq*` gems in its `Gemfile`, `config/sidekiq.yml` (or keep it as data until every installation has run the first-boot Redis import, which reads its schedule when Redis has none), `config/initializers/sidekiq.rb` (death handlers: register them with `ThecoreBackgroundJobs.on_job_failure`, which passes a `JobFailure`, not a Sidekiq job hash), every `sidekiq_options` in its jobs, native Sidekiq workers (`include Sidekiq::Worker`/`Sidekiq::Job`, to become ActiveJob jobs), and in its compose the worker's `sidekiq` command and `sidekiqmon` healthcheck (to `bin/jobs`).
- `DemoWorker` is deleted.
- `ThecoreBackgroundJobs.update_cron_schedules` is gone: `ThecoreBackgroundJobs::Schedules.sync!` replaces it.

## [3.0.13] - 2026-12-04

### Changed
- `sidekiq` is required as `~> 7.3, >= 7.3.10` (was `~> 7.0`), private ticket 6511: 7.3.10 is the first 7.3 that locks `connection_pool` below 3. With the old range a host's `bundle update --all` could pick `connection_pool` 3 and stay on sidekiq 7.3.9, while other hosts resolved 7.3.10 with `connection_pool` 2.5. Test: `test/gemspec_dependencies_test.rb`.

## [3.0.12] - 2026-11-26

### Security
- `ThecoreSettings::Setting#reload_schedules` (the `after_save` that reloads the Sidekiq cron schedules) is `private` (private ticket 6314): a callback is lifecycle, not API, and the API's `a[methods]` could call it. It still fires on save as before. Test: `test/concern_thecore_settings_test.rb`.
