# thecore_background_jobs — AI Context

## What this is

A Rails engine gem (Ruby) of the Thecore framework that runs every Thecore host app's background
jobs on **Solid Queue** (thecore ADR 0017; Sidekiq left in one step): the production queue adapter,
Solid Queue's tables (in the app's own PostgreSQL database), the worker configuration, and the
failure policy (failure hook, capped failed jobs, no retries by default), and the admins-only jobs
monitor (Mission Control – Jobs at `/jobs`). Host apps get it through
`thecore_backend_commons`, never declared directly. Part of the framework documented at
https://github.com/gabrieletassoni/thecore/tree/release/3.

## Key files

| File | Purpose |
|---|---|
| `lib/thecore_background_jobs.rb` | Requires everything below; queue names (`queue_name`, `queue_names`); the failure hook (`on_job_failure`, `remove_job_failure_handler`, `job_failure_handlers`, `record_job_failure`); `monitor_path` (the jobs monitor's path, `/jobs` under `RAILS_RELATIVE_URL_ROOT`: thecore_ui_rails_admin's `active_job_monitor` frames it); `email_setup` (SMTP options from `ThecoreSettings ns: :smtp`) |
| `lib/thecore_background_jobs/engine.rb` | `preserve_finished_jobs = false`; points `SOLID_QUEUE_CONFIG`/`SOLID_QUEUE_RECURRING_SCHEDULE` at `config/solid_queue/` unless the host has its own; applies `JobFailurePolicy`, registers `DiscardedJobLogger` and `KilledJobs`; includes `FailedJobsPruning` in `SolidQueue::FailedExecution` |
| `lib/thecore_background_jobs/job_failure_policy.rb` | `THECORE_JOB_RETRIES` / `THECORE_FAILED_JOBS_KEPT`: validated at boot (invalid = refuses to boot); prepends `FailureRecording` and adds the global `retry_on` to `ActiveJob::Base` |
| `lib/thecore_background_jobs/failure_recording.rb` | Wraps `ActiveJob::Base#perform_now`: a final failure goes to the hook, then is re-raised |
| `lib/thecore_background_jobs/job_failure.rb` | `JobFailure` (Data): `job_name` (class or `Mailer#action`), `queue`, `job_id`, `global_ids`, `error`, `error_message`; never the arguments |
| `lib/thecore_background_jobs/killed_jobs.rb` | Reports jobs failed with their dead worker (`fail_many_claimed.solid_queue`) |
| `lib/thecore_background_jobs/failed_jobs_pruning.rb` | Keeps only the latest `THECORE_FAILED_JOBS_KEPT` failed executions |
| `lib/thecore_background_jobs/discarded_job_logger.rb` | Default failure handler: one Rails log line per failure |
| `config/initializers/queue_adapter.rb` | Production `queue_adapter = :solid_queue` |
| `config/initializers/queues_config.rb` | ActiveStorage (analysis, purge, transform, preview_image, mirror), ActionMailbox and mailer queues named `<COMPOSE_PROJECT_NAME>_<purpose>` (`notset_` when unset), and `ActiveJob::Base.default_queue_name` = `queue_name(:default)` for jobs without `queue_as` (Turbo's); `test/framework_job_queues_test.rb` checks every framework job is on a polled queue |
| `config/solid_queue/queue.yml`, `recurring.yml` | Worker configuration: one dispatcher, one worker on the installation's queues (polling 1 s), one scheduler (dynamic tasks) |
| `db/migrate/20261204000001_create_solid_queue_tables.rb` | Solid Queue 1.7.2's schema as a migration (added to the app's migration paths by `config/initializers/add_to_db_migrations.rb`) |
| `lib/thecore_background_jobs/schedules.rb` | `Schedules`: the `cron_for_*` Settings become Solid Queue dynamic recurring tasks (`sync!`, at boot and after each committed change; `write(job_class_name, cron)` for code that sets one; blank = off; `settings` / `setting_job_names` list the `cron_for_*` Settings) |
| `lib/thecore_background_jobs/boot_safety.rb` | `BootSafety.tables_ready?(*models)` and `BootSafety.log(component, level, message)`, shared by the boot-time steps (`Schedules.sync!`, `RedisImport.run!`) so they never break a boot |
| `lib/thecore_background_jobs/redis_import.rb` | `RedisImport.run!` (at boot, after `Schedules.sync!`): the first boot with `REDIS_URL` set moves the installation's pending (`queue:<its queue_names>`) and scheduled (`schedule`) Sidekiq jobs to Solid Queue keeping their time (native `PrintWorker`/`ImportItemCodesFromXlsWorker` become `PrintJob`/`ImportItemCodesFromXlsJob` when defined, and their schedules those jobs' `cron_for_*` Settings: `NATIVE_WORKERS`), deletes each from Redis after its commit, skips `retry`/`dead`/`failed`, writes the effective schedules (sidekiq-scheduler's `schedules` hash, else the host's `config/sidekiq.yml`; other `cron_for_*` blanked) and logs a summary (Rails log, plus an `info` `IntegrationLog` when the host has that model). Once per installation: marker Setting `thecore_background_jobs.redis_import_done_at`; `rails thecore_background_jobs:redis_import` forces a rerun. The only shipped file allowed to know Sidekiq's Redis layout; removed once every installation has run it |
| `config/initializers/concern_thecore_settings.rb` | `after_commit` on a `cron_for_*` Setting (or one renamed away from it) runs `Schedules.sync!` (the callback `reload_schedules` is private: never API, private ticket 6314) |
| `config/initializers/after_initialize.rb` | Includes the concern into `ThecoreSettings::Setting`, then `Schedules.sync!` at boot (skipped while the tables don't exist), then `RedisImport.run!` unless `config.thecore_background_jobs.redis_import_at_boot` (engine default `true`) is `false` |
| `config/routes.rb` | Mounts Mission Control – Jobs at `monitor_path` behind `AdminConstraint`; `/sidekiq(/*path)` → 301 to it (the only mention of Sidekiq allowed in shipped files) |
| `lib/thecore_background_jobs/admin_constraint.rb` | `AdminConstraint.matches?(request)`: Warden's `:user` (Devise's scope) with `admin?`; otherwise the router answers 404 |
| `app/controllers/thecore_background_jobs/monitor_controller.rb` | Mission Control's `base_controller_class`: 403 unless `AdminConstraint` matches, which is why its HTTP basic auth is off (set in the engine with `adapters = [:solid_queue]`) |
| `docs/adr/0001-failed-jobs-recorded-not-retried.md` | Why the failure policy looks like this |

## Conventions

- Queue names always start with `ENV["COMPOSE_PROJECT_NAME"]`; the worker polls exactly
  `ThecoreBackgroundJobs.queue_names` (exact names are Solid Queue's fastest query). A job on any
  other queue never runs.
- The worker container runs the host's `bin/jobs`, Solid Queue's standard script, which hosts
  create with `bin/rails generate thecore_background_jobs:install`
  (`lib/generators/thecore_background_jobs/install/`, template `templates/jobs`; the dummy app's
  `test/dummy/bin/jobs` must stay identical, `test/generators/install_generator_test.rb` checks):
  one per installation, so there is one scheduler; no Puma plugin. The generator also writes
  `config.thecore_background_jobs.redis_import_at_boot = false` into the host's
  `config/environments/test.rb`, so host test boots never import from the development Redis (the
  dummy sets it only with `DUMMY_REDIS_IMPORT_AT_BOOT=false`, so other boot tests see the default).
- Failure handlers receive a `JobFailure`, never the job's arguments. Hosts register theirs with
  `ThecoreBackgroundJobs.on_job_failure(handler)` from an initializer; they never write `retry_on`.
- Never reference Sidekiq here: `test/gemspec_dependencies_test.rb` fails if a shipped file mentions it.
  The two named exceptions (`ALLOWED_MENTIONS`): the `/sidekiq` redirect in `config/routes.rb` and
  `lib/thecore_background_jobs/redis_import.rb`, which reads Sidekiq's Redis with `redis-client`
  only (no `Sidekiq` constant, no Sidekiq gem).
- The jobs monitor's path comes from `ThecoreBackgroundJobs.monitor_path`, never a literal `/jobs`.
  Mission Control needs the host's asset pipeline (Sprockets) and importmap; the dummy app has both
  (`sprockets-rails` in the Gemfile, `app/assets/config/manifest.js`) and runs `Warden::Manager`,
  so tests sign in with `Warden::Test::Helpers#login_as(user, scope: :user, store: false)`
  (`test/jobs_monitor_test.rb`).
- Cron schedules live only in `ThecoreSettings` (`ns: "schedules"`, key `cron_for_<job_name>`, e.g.
  `cron_for_import_all_job` for `ImportAllJob`); no `recurring.yml` task. Each non-blank one is a
  dynamic recurring task keyed by the class name on the `_default` queue; blank or deleted = job off;
  a missing class, or a constant that isn't an `ActiveJob::Base` subclass, only logs a warning and
  leaves the job off. Only the Setting's `raw` cron counts: its `enabled` column is ignored, exactly
  as release/3's `update_cron_schedules` ignored it (switch a job off by blanking the cron). Every
  dynamic task belongs to a Setting: `sync!` deletes the others. Defaults come from the host's seeds;
  code writes a schedule with `ThecoreBackgroundJobs::Schedules.write`, never by creating Solid Queue
  tasks itself, and reads which jobs have one with `Schedules.settings` / `Schedules.setting_job_names`
  (the first-boot Redis import does). Raw SQL goes through Arel (`arel_table[:key].matches`), never a
  string `where`.

## Running tests

Tests run on **PostgreSQL only**, never SQLite. The dummy app (`test/dummy`) connects to `PGHOST`
(default `db`), `PGPORT`, `PGUSER`/`PGPASSWORD` (default `postgres`), and the test database is
`THECORE_BG_JOBS_TEST_DB` (default `thecore_background_jobs_test`). The test helper creates it
when missing and runs every migration the app sees (this gem's, thecore_settings', the dummy
app's), so there is no schema.rb. When `DATABASE_URL` is set (the devcontainer points it at the
host's dev database), `test/dummy/config/boot.rb` keeps its server and credentials but swaps in
the same database name. Give each parallel run its own database name:

```bash
bundle install
THECORE_BG_JOBS_TEST_DB=thecore_background_jobs_test_<branch> bin/test          # whole suite
THECORE_BG_JOBS_TEST_DB=thecore_background_jobs_test_<branch> bin/test test/worker_test.rb
```

- Tests that need Solid Queue's tables or a real worker include `SolidQueueTestHelper`
  (`test/support/solid_queue_test_helper.rb`): no transaction, tables cleaned, query cache off,
  `with_solid_queue_adapter` to enqueue for real, `run_worker(env:) { condition }` to run the dummy
  app's `bin/jobs` until the condition holds, `boot_app(script, env)` to boot in a fresh process
  (for the boot-time environment variables).
- `test/dummy/app/jobs/probe_job.rb` (from `ActiveJob::Base`, like the ATOMs' jobs),
  `probe_scheduled_job.rb` (scheduled by `cron_for_probe_scheduled_job`, its own adapter is
  `:solid_queue` so the tests' worker really enqueues it; logs to `THECORE_BG_JOBS_SCHEDULE_LOG`),
  `application_probe_job.rb`, `app/mailers/probe_mailer.rb` and `ProbeRecord` are the jobs the tests
  run; `config/initializers/failure_probe.rb` writes every failure as a JSON line to
  `THECORE_BG_JOBS_FAILURE_LOG` in a worker the tests start.
- `test/redis_import_test.rb` needs a real Redis: `THECORE_BG_JOBS_TEST_REDIS_URL` (default: the
  devcontainer's `REDIS_URL` host with database 13, else `redis://localhost:6379/13`), flushed before
  and after each test (`test/support/redis_test_helper.rb` writes payloads the way Sidekiq 7.3 does).
  The test helper unsets `REDIS_URL` before booting, so the suite never imports from the development
  Redis. The dummy app has an `integration_logs` table but no `IntegrationLog` model: the test that
  needs one defines it.
- `test/concern_thecore_settings_test.rb` and `test/gemspec_dependencies_test.rb` are
  self-contained (`ruby -Itest <file>`) and also run inside `bin/test`.
- CI (`.github/workflows/gempush.yml`) runs the suite on PostgreSQL 15 and Redis 7 before publishing.

## Release

Bump `lib/thecore_background_jobs/version.rb` and push to `release/3`:
`.github/workflows/gempush.yml` tags the version and publishes it to RubyGems.org. A push that
doesn't change the version publishes nothing, and no other branch ever publishes. Then, in each host
app, `bundle update thecore_background_jobs --conservative` and commit `Gemfile.lock` together with
the moved submodule pointer.

## Security scanning

Configured in the GitHub repository settings, not in files:

- **CodeQL** default setup (Ruby, the Actions workflows, and JavaScript/TypeScript where the gem
  ships any): on every push to `release/3`, on pull requests and weekly. Findings: Security → Code
  scanning.
- **Secret scanning with push protection**: a push containing a recognised secret is rejected. It
  is the only check that blocks anything. If it fires on a real secret, remove it from the commit and
  rotate the secret; never bypass it.
- **Dependabot alerts and security updates**, but no `dependabot.yml`, so no routine version-bump
  pull requests. This gem commits no `Gemfile.lock`, so Dependabot only sees the gemspec and the
  workflow Actions: CVEs in the resolved Ruby dependencies are caught by `bundler-audit` in the host
  apps' pipelines, whose `Gemfile.lock` resolves every ATOM.
- Findings never block a release: GitHub notifies the owner. When one needs work, open a GitHub
  issue (see Agent skills).

## Agent skills

### Issue tracker

Tasks, issues, bugs, tickets and specs for this repository live **only** in its GitHub Issues
(`gabrieletassoni/thecore_background_jobs`), handled with the `gh` CLI. See `docs/agents/issue-tracker.md`.

**Mandatory rule.** Whenever a skill or development work creates, reads, updates, comments on,
assigns, blocks or closes a task, issue, bug, ticket or spec (for example /to-tickets, /to-spec,
/triage, /wayfinder, /implement, /diagnosing-bugs, /code-review, closing a piece of work, a bug found
during a session), do it in this repository's GitHub Issues following `docs/agents/issue-tracker.md`.
Never use private tracker, `.scratch/` or local Markdown files as a tracker: private tracker is only for the repositories
on Bancolini's GitLab. `#123` means a GitHub issue number of this repository. If `gh` doesn't work,
stop and say so instead of falling back to another tracker.

### Triage labels

The five canonical triage roles map to GitHub labels with the same name (`needs-triage`,
`needs-info`, `ready-for-agent`, `ready-for-human`, `wontfix`). See `docs/agents/triage-labels.md`.

### Domain docs

Single-context: one `GLOSSARY.md` and `docs/adr/` at the repo root, created lazily when the first
term or decision is resolved. See `docs/agents/domain.md`.

### Skills

Matt Pocock's skills come from the `mattpocock-skills` Claude Code plugin installed on the
developer's **host** (`claude plugins install mattpocock-skills`, official marketplace), never
vendored here: no `.agents/skills/`, `.claude/commands/` or `skills-lock.json`. Its `ask-matt` skill
maps how the skills connect.
