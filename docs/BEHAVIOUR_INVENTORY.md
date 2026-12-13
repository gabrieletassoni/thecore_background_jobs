# Behaviour inventory: thecore_background_jobs

- **ATOM**: thecore_background_jobs, release line 3 (3.4.0)
- **Last full audit**: 2026-12-13 (3.4.0)
- **Seams**: [Jobs monitor](#jobs-monitor) (confirmed, #11 #12) · [Queue names](#queue-names) (confirmed) · [Failure policy and hook](#failure-policy-and-hook) (confirmed) · [Schedules](#schedules) (confirmed) · [Worker configuration and install generator](#worker-configuration-and-install-generator) (confirmed) · [Redis import, first boot](#redis-import-first-boot) (confirmed) · [Email setup](#email-setup) (confirmed) · [Abilities initializer](#abilities-initializer) (confirmed)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `BGJ-`, to
confirmed 2026-12-12). Inventory, tests and code change in the same commit.

## Jobs monitor

Mission Control – Jobs mounted at `ThecoreBackgroundJobs.monitor_path` for admins only, and the old `/sidekiq` path redirecting to it. Entry points: `config/routes.rb`, `ThecoreBackgroundJobs::AdminConstraint.matches?` (`lib/thecore_background_jobs/admin_constraint.rb`), `ThecoreBackgroundJobs::MonitorController` (`app/controllers/thecore_background_jobs/monitor_controller.rb`, Mission Control's `base_controller_class`), the Mission Control settings in `lib/thecore_background_jobs/engine.rb` and `ThecoreBackgroundJobs.monitor_path` (`lib/thecore_background_jobs.rb`). Values below come from probes in the Dummy app on PostgreSQL (2026-12-05), except BGJ-010 (read only).

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-001 | security | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` (anonymous, non-admin, admin only) |
| BGJ-002 | security | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-003 | security | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-004 | security | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` (no header case only) |
| BGJ-005 | other | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-006 | data integrity | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-007 | host contract | confirmed | existing, not id-named: `test/jobs_monitor_test.rb` (unset only) |
| BGJ-008 | host contract | disputed: [#11](https://github.com/gabrieletassoni/thecore_background_jobs/issues/11) | existing, not id-named: `test/jobs_monitor_test.rb` (GET only) |
| BGJ-009 | host contract | disputed: [#12](https://github.com/gabrieletassoni/thecore_background_jobs/issues/12) | |
| BGJ-010 | host contract | confirmed | |

**BGJ-001 Who may open the monitor.** Given a request, when `AdminConstraint.matches?(request)` is called, then it returns `true` only when `request.env["warden"].authenticate(scope: :user)` returns a user whose `admin?` is truthy: `admin? == true` → `true`, `admin? == "yes"` → `true`, `admin? == false` → `false`, `admin? == nil` → `false`, a user without an `admin?` method → `false`, no signed-in user → `false`, no `warden` key in the env → `false`, an admin signed in only under the `:admin` scope → `false`. It always returns a boolean.

**BGJ-002 The router hides the monitor from non-admins.** Given an anonymous visitor or a signed-in user with `admin? == false`, when they `GET /jobs`, `GET /jobs/applications/dummy/failed/jobs` or `POST /jobs/applications/dummy/jobs/x/retry`, then each answers `404` and no job changes.

**BGJ-003 The monitor refuses non-admins without the route constraint.** Given Mission Control's controllers reached without the route constraint (`MissionControl::Jobs::QueuesController.action(:index)` called directly with a Rack env), when the visitor is anonymous or a non-admin, then the answer is `403`.

**BGJ-004 No HTTP basic auth.** Given a signed-in admin, when they `GET /jobs` with no `Authorization` header, then the page answers `200` (after Mission Control's redirects). An `Authorization: Basic` header changes nothing: an admin still gets `200`, an anonymous visitor still `404`.

**BGJ-005 Admins see queues, recurring tasks and failed jobs.** Given a signed-in admin, when a `ProbeJob` is enqueued on `ThecoreBackgroundJobs.queue_name(:default)` and they `GET /jobs`, then the page shows that queue name (`notset_default` when `COMPOSE_PROJECT_NAME` is unset). Given a dynamic recurring task `probe_every_hour`, `GET /jobs/applications/dummy/recurring_tasks` answers `200` and lists `probe_every_hour`. Given a failed `ProbeJob`, `GET /jobs/applications/dummy/failed/jobs` answers `200` and lists its `active_job_id`.

**BGJ-006 Admins retry or discard a failed job.** Given a failed `ProbeJob` and a signed-in admin, when they `POST /jobs/applications/dummy/jobs/<active_job_id>/retry`, then the answer is a redirect, no failed execution is left and the job has a ready execution. When they `POST …/<active_job_id>/discard` instead, the answer is a redirect and the job row is deleted.

**BGJ-007 Where the monitor lives.** Given `RAILS_RELATIVE_URL_ROOT`, when `ThecoreBackgroundJobs.monitor_path` is called, then: unset → `"/jobs"`, `""` → `"/jobs"`, `"/"` → `"/jobs"`, `"/app"` → `"/app/jobs"`, `"/app/"` → `"/app/jobs"`. thecore_ui_rails_admin's `active_job_monitor` frames this path.

**BGJ-008 The old Sidekiq path redirects to the monitor.** *Today*: Given any visitor, when they request `/sidekiq`, `/sidekiq/`, `/sidekiq/retries`, `/sidekiq/recurring-jobs` or `/sidekiq?x=1` with `GET`, or `POST /sidekiq/queues`, then the answer is `301` to `http://www.example.com/jobs` (the monitor path, sub-path and query dropped). `/sidekiqfoo` answers `404`.
*Intended* (maintainer, 2026-12-12, [#11](https://github.com/gabrieletassoni/thecore_background_jobs/issues/11)): kept until every installation has run the Redis import, then removed together with `RedisImport` (BGJ-008 deleted then).

**BGJ-009 The host signs users in through Warden.** *Today*: Given a host app, when the monitor checks a request, then it needs Warden's middleware in the Rack env (as Devise sets it, thecore_auth_commons) with the users in the `:user` scope, each responding to `admin?`. Without Warden in the env nobody, admins included, opens the monitor (BGJ-001).
*Intended* (maintainer, 2026-12-12, [#12](https://github.com/gabrieletassoni/thecore_background_jobs/issues/12)): `warden` is declared in the gemspec (every host already has it through Devise); the behaviour stays as written.

**BGJ-010 The host provides Mission Control's assets.** Given a host app, when an admin opens the monitor, then its pages need the host's Sprockets asset pipeline and importmap, as the Dummy app has them (`sprockets-rails`, `app/assets/config/manifest.js`). Not probed without them.

## Queue names

Which queue every job goes to. `ThecoreBackgroundJobs.queue_name(purpose)`, `queue_names` and
`QUEUE_PURPOSES` (`lib/thecore_background_jobs.rb`); the framework jobs' queues and the default
queue set at boot by `config/initializers/queues_config.rb`. The worker polls exactly
`queue_names` (Worker configuration seam). Probed with plain Ruby for the names (2026-12-12); the
framework queues come from `test/framework_job_queues_test.rb`, which boots the Dummy app per case.

Callers: every job of the release/3 ATOMs and hosts declares `queue_as { ThecoreBackgroundJobs.queue_name(:default) }`:
thecore_auth_commons (`BackgroundLdapImportJob`), thecore_backend_commons, thecore-example-items-importer,
thecore_print_commons, zpl_management, thecore-tracker-tracks, myshop_models (2), myapp, and MyApp
ACME's own jobs (`app/jobs`, 3 files).

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-011 | host contract | confirmed | |
| BGJ-012 | host contract | confirmed | existing, not id-named: `test/worker_configuration_test.rb` |
| BGJ-013 | host contract | confirmed | existing, not id-named: `test/framework_job_queues_test.rb` |
| BGJ-014 | host contract | confirmed | |

**BGJ-011 A queue's name.** When `queue_name(purpose)` is called, then it answers
`"<COMPOSE_PROJECT_NAME>_<purpose>"`, the variable read at that call (at each enqueue for a
`queue_as` block): `acme` → `acme_default`, case and dashes kept (`ACME` → `ACME_default`,
`my-app` → `my-app_default`); unset, `""` or only spaces → `notset_default`.

**BGJ-012 The installation's queues.** When `queue_names` is called, then it answers the six purposes in
this order: `default`, `mailers`, `storage_analysis`, `storage_purge`, `mailbox_incinerate`,
`mailbox_routing`, each as `queue_name(purpose)` (`notset_default`, `notset_mailers`, … when unset).

**BGJ-013 Framework jobs are on polled queues.** Given the app booted with a `COMPOSE_PROJECT_NAME`, then
Active Storage's analyze, transform and preview-image jobs go to `<p>_storage_analysis`, purge to
`<p>_storage_purge`, mirror to `<p>_default`; Action Mailbox incineration to `<p>_mailbox_incinerate`,
routing to `<p>_mailbox_routing`; `deliver_later` mails to `<p>_mailers`; and every job without its own
`queue_as` (Turbo's broadcast jobs) to `<p>_default`: all in `queue_names`. These are fixed at boot.

**BGJ-014 A job's queue is the host's duty.** Given a host or ATOM job, then it runs only if its queue is
one of `queue_names`: a job declaring another queue (`queue_as :default`, the literal `default`) is
stored and never picked up by the worker. Jobs declare `queue_as { ThecoreBackgroundJobs.queue_name(:default) }`
(block form: chosen at each enqueue).

## Failure policy and hook

What happens to a job that fails, app-wide (ADR 0001 of this gem). `JobFailurePolicy`
(`THECORE_JOB_RETRIES`, `THECORE_FAILED_JOBS_KEPT`, validated at boot), `FailureRecording` (prepended
to `ActiveJob::Base`), `JobFailure`, `on_job_failure` / `remove_job_failure_handler` /
`record_job_failure`, `DiscardedJobLogger`, `KilledJobs`, `FailedJobsPruning`, wired by
`lib/thecore_background_jobs/engine.rb`. Read from the code, the ADR and the existing tests
(2026-12-12). Callers: MyApp ACME registers its `JobFailureLog` handler (`config/initializers/job_failure_log.rb`).

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-015 | host contract | confirmed | existing, not id-named: `test/job_failure_policy_boot_test.rb` |
| BGJ-016 | data integrity | confirmed | existing, not id-named: `test/job_failure_policy_boot_test.rb`, `test/worker_test.rb` |
| BGJ-017 | security | confirmed | existing, not id-named: `test/job_failure_hook_test.rb` |
| BGJ-018 | host contract | confirmed | existing, not id-named: `test/job_failure_hook_test.rb` |
| BGJ-019 | security | confirmed | existing, not id-named: `test/job_failure_hook_test.rb` |
| BGJ-020 | data integrity | confirmed | existing, not id-named: `test/killed_jobs_test.rb` |

**BGJ-015 Retries.** Given `THECORE_JOB_RETRIES` unset, blank or `0`, when a job fails, then it runs once and
is not retried; given `2`, it is retried twice (`retry_on StandardError, attempts: 3, wait:
:polynomially_longer` on `ActiveJob::Base`) and reported once, after the last attempt; surrounding blanks
are accepted; any other value (`abc`, `-1`, `1.5`) refuses to boot, web and worker, with
`JobFailurePolicy::InvalidValue` naming the variable.

**BGJ-016 Failed jobs kept.** Given `THECORE_FAILED_JOBS_KEPT` unset or blank, then after each failure only
the latest failed execution (and its job) stays; given `2`, the latest two; `0` or any non-whole value
refuses to boot. Finished jobs are deleted at once (`preserve_finished_jobs = false`).

**BGJ-017 Every final failure is reported once, without arguments.** When any job finally fails (a job on
`ActiveJob::Base`, an `ApplicationJob`, a `deliver_later` mail, a job whose record was deleted after
enqueue), then every handler receives one `JobFailure`: `job_name` (the class, or `Mailer#action` for a
mail), `queue`, `job_id`, `global_ids` (the records' GlobalIDs) and `error`, never the arguments; the job's
own error is then raised again (Solid Queue keeps the failed execution). A successful job reports nothing.

**BGJ-018 Failure handlers.** When `on_job_failure(handler)` (or a block) is called, then the handler is
registered and returned; the same handler twice is called once; anything not responding to `call`
raises `ArgumentError`; `remove_job_failure_handler` unregisters it; a handler that raises is logged and
skipped, the other handlers still run and the job's own error is still raised.

**BGJ-019 The default log line.** Given no host handler, when a job fails, then the Rails log gets one
error line `Background job <job_name> failed: queue=<queue> job_id=<id> global_ids=<ids> error=<Class>:
<message>` (message cut at 500 characters), never the arguments.

**BGJ-020 Jobs killed with their worker.** Given a worker that dies (killed, OOM, stop past the shutdown
timeout), when Solid Queue fails its claimed jobs (`fail_many_claimed.solid_queue`), then each is
reported to the handlers like BGJ-017, and the failed executions are pruned to
`THECORE_FAILED_JOBS_KEPT` only after all are reported.

## Schedules

The `cron_for_*` Settings as Solid Queue dynamic recurring tasks (thecore ADR 0017).
`ThecoreBackgroundJobs::Schedules` (`lib/thecore_background_jobs/schedules.rb`), the Setting callback
(`config/initializers/concern_thecore_settings.rb`) and the boot sync (`config/initializers/after_initialize.rb`).
Read from the code and `test/schedules_test.rb`, `test/schedules_worker_test.rb` (real workers).
Callers: hosts' and ATOMs' seeds write the defaults (`Thecore::Seed.save_setting :schedules, :cron_for_…`,
e.g. MyApp ACME `DefaultSchedules`, thecore_auth_commons' LDAP import), `RedisImport`, RailsAdmin's
Settings editor.

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-021 | host contract | disputed: [#14](https://github.com/gabrieletassoni/thecore_background_jobs/issues/14) | existing, not id-named: `test/schedules_test.rb` |
| BGJ-022 | host contract | confirmed | existing, not id-named: `test/schedules_test.rb`, `test/schedules_worker_test.rb` |
| BGJ-023 | data integrity | confirmed | existing, not id-named: `test/schedules_test.rb` |
| BGJ-024 | external integrations | confirmed | existing, not id-named: `test/schedules_test.rb` |
| BGJ-025 | host contract | confirmed | existing, not id-named: `test/schedules_test.rb` |

**BGJ-021 Which Setting schedules which job.** *Today*: Then the Setting `schedules.cron_for_<job_class.underscore>`
schedules that job (`ImportAllJob` ↔ `cron_for_import_all_job`); other keys of the `schedules` namespace
are not schedules; the Setting's `enabled` column is ignored, only `raw` counts.
*Intended* (maintainer, 2026-12-13, [#14](https://github.com/gabrieletassoni/thecore_background_jobs/issues/14)): `enabled: false` also switches the job off, like a blank cron.

**BGJ-022 A schedule follows its Setting, without a restart.** Given a non-blank cron in a `cron_for_*`
Setting, then the job has one dynamic recurring task keyed by its class name, on
`queue_name(:default)`, six-field crons kept; at boot (skipped with a log line while the tables don't
exist) and after every committed create, update, destroy or rename away of such a Setting, the tasks are
made to match: saving the same cron leaves the task alone, a changed cron replaces it (a running
scheduler picks it up), a blank or deleted Setting removes it, a task no Setting asks for is removed.

**BGJ-023 Bad Settings never break anything.** Given a `cron_for_*` Setting naming a class that doesn't
exist or isn't an ActiveJob job, then the job is not scheduled and a warning is logged; given a cron that
doesn't parse, not scheduled and an error logged; nothing raises, at boot or on save.

**BGJ-024 Scheduling races.** Given two processes booting together, when both schedule the same task,
then one wins and the other's `RecordNotUnique` is swallowed.

**BGJ-025 The API for code.** `Schedules.write(job_class_name, cron)` writes (or blanks) the Setting and
returns it, the callback then schedules or unschedules; `setting_job_names` lists the jobs that have a
`cron_for_*` Setting, blank ones included; `setting_key` / `job_class_name` convert between the two.

## Worker configuration and install generator

How the worker runs. `config/solid_queue/queue.yml`, `recurring.yml`, the `solid_queue_config`
initializer in `engine.rb`, `config/initializers/queue_adapter.rb`, the Solid Queue tables migration
(`db/migrate/20261204000001_create_solid_queue_tables.rb`, added to the host's paths by
`config/initializers/add_to_db_migrations.rb`), the `thecore_background_jobs:install` generator
(`lib/generators/…/install`). Read from the code and `test/worker_configuration_test.rb`,
`test/generators/install_generator_test.rb`, `test/worker_test.rb`. Callers: every host's `bin/jobs`
(worker container) and `config/environments/test.rb`.

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-026 | host contract | confirmed | existing, not id-named: `test/worker_configuration_test.rb` |
| BGJ-027 | host contract | confirmed | existing, not id-named: `test/worker_configuration_test.rb` |
| BGJ-028 | host contract | confirmed | existing, not id-named: `test/job_failure_policy_boot_test.rb` |
| BGJ-029 | host contract | confirmed | existing, not id-named: `test/generators/install_generator_test.rb` |
| BGJ-030 | data integrity | confirmed | existing, not id-named: `test/worker_test.rb` |

**BGJ-026 Which worker configuration.** Given no `SOLID_QUEUE_CONFIG` / `SOLID_QUEUE_RECURRING_SCHEDULE`
and no host `config/queue.yml` / `config/recurring.yml`, then those variables point at the gem's files;
a host's own file or variable wins.

**BGJ-027 The worker.** Then `bin/jobs` runs one dispatcher (polling 1 s, batch 500), one worker (1
process, 3 threads, polling 1 s) on exactly `queue_names`, and one scheduler with dynamic tasks; the
gem's `recurring.yml` has no static task.

**BGJ-028 The adapter.** Then production runs on `:solid_queue`, in the app's own database; development
stays on `:async`, test on the app's choice.

**BGJ-029 The install generator.** When `bin/rails generate thecore_background_jobs:install` runs, then it
writes an executable `bin/jobs` (Solid Queue's standard script, the same as the Dummy app's) and, once,
`config.thecore_background_jobs.redis_import_at_boot = false` into `config/environments/test.rb` (a host
without that file only gets `bin/jobs`).

**BGJ-030 A job runs in the worker.** Given a job enqueued by the web process, then a `bin/jobs` worker
runs it and the finished job is deleted.

## Redis import, first boot

The one-time move from Sidekiq's Redis to Solid Queue (thecore ADR 0017). `RedisImport.run!`
(`lib/thecore_background_jobs/redis_import.rb`), at boot unless `redis_import_at_boot` is false, and
`rails thecore_background_jobs:redis_import` (forces a rerun). Temporary: removed with BGJ-008 once every
installation has run it (#11: every Labs backend done 2026-12-05; customer installations still to update). Read from the code and `test/redis_import_test.rb` (fake Redis).

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-031 | data integrity | confirmed | existing, not id-named: `test/redis_import_test.rb` |
| BGJ-032 | data integrity | confirmed | existing, not id-named: `test/redis_import_test.rb` |
| BGJ-033 | data integrity | confirmed | existing, not id-named: `test/redis_import_test.rb` |
| BGJ-034 | external integrations | confirmed | existing, not id-named: `test/redis_import_test.rb` |
| BGJ-035 | host contract | confirmed | existing, not id-named: `test/redis_import_test.rb` |

**BGJ-031 Pending and scheduled jobs move.** Given `REDIS_URL` and Sidekiq jobs in this installation's
queues (`queue:<queue_names>`) and in `schedule`, when the import runs, then each becomes a Solid Queue
job at its time and is deleted from Redis after its commit; another installation's jobs stay in Redis;
`retry`, `dead` and `failed` are skipped, logged and left in Redis; a payload whose class no longer
exists stays in Redis; a native worker (`PrintWorker`, `ImportItemCodesFromXlsWorker`) becomes its
ActiveJob job when installed, else stays.

**BGJ-032 Once per installation.** When it has completed, then the Setting
`thecore_background_jobs.redis_import_done_at` is written and later boots do nothing; running it twice
never enqueues twice; no `REDIS_URL`: nothing happens; Redis unreachable: logged, not marked done, tried
again at the next boot.

**BGJ-033 The effective schedules.** Then the schedules in Redis (sidekiq-scheduler's hash, jobs switched
off there stay off, native workers mapped to their jobs), else the host's `config/sidekiq.yml`, become the
`cron_for_*` Settings, and any other `cron_for_*` Setting is blanked; with neither, Settings are left alone.

**BGJ-034 The summary.** Then a summary is logged; when the host has `IntegrationLog`, also an `info` entry
there.

**BGJ-035 Not in tests.** Given `redis_import_at_boot = false` (hosts' test environment), the boot imports
nothing; an explicit `rails thecore_background_jobs:redis_import` still does.

## Email setup

`ThecoreBackgroundJobs.email_setup` (`lib/thecore_background_jobs.rb`): SMTP delivery options from the
`smtp` Settings. Read and probed by reading (2026-12-12). Callers: myshop_models' `EmployeeMailer`
(`delivery_method_options: ThecoreBackgroundJobs.email_setup`) only; thecore_backend_commons has its own
`SmtpConfig` for every other mailer.

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-036 | external integrations | disputed: [#15](https://github.com/gabrieletassoni/thecore_background_jobs/issues/15) | |

**BGJ-036 SMTP options.** *Today*: Given the `smtp` Settings, when `email_setup` is called, then it answers
`{domain:, address:, port: <integer>, enable_starttls_auto: (raw == "true")}` plus `user_name`, `password`
when not blank and `authentication` when not blank nor `none`; a missing `smtp` row (no row for that key)
raises `NoMethodError`.
*Intended* (maintainer, 2026-12-13, [#15](https://github.com/gabrieletassoni/thecore_background_jobs/issues/15)): dropped; myshop_models' `EmployeeMailer` moves to thecore_backend_commons' `SmtpConfig` first (pair).

## Abilities initializer

`Abilities::ThecoreBackgroundJobs` (`config/initializers/abilities.rb`), merged into every host's Ability
by thecore_auth_commons (AUTH-032). Read.

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-037 | other | disputed: [#16](https://github.com/gabrieletassoni/thecore_background_jobs/issues/16) | |

**BGJ-037 No rule.** *Today*: When an Ability is built, then `Abilities::ThecoreBackgroundJobs` adds no rule for
anyone (its admin branch is empty); the monitor's access is BGJ-001/003, not CanCan.
*Intended* (maintainer, 2026-12-13, [#16](https://github.com/gabrieletassoni/thecore_background_jobs/issues/16)): deleted (dead code).

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_background_jobs#10, 2026-12-06) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `lib/thecore_background_jobs/redis_import.rb:207` `"IntegrationLog".safe_constantize` | Redis import, first boot | C | host contract (`severity`, `description`, `data`; myapp-acme): the Dummy app has the `integration_logs` table, the test defines the model; present and absent cases tested |
| `lib/thecore_background_jobs/redis_import.rb:150` `active_job_class` (`safe_constantize` of a payload's job class and of `NATIVE_WORKERS`' `PrintJob`, `ImportItemCodesFromXlsJob`) | Redis import, first boot | C | host contract: the job classes the host loads (its own and its ATOMs', thecore_print_commons and thecore-example-items-importer for the native workers, mapped by name); the Dummy app's `ProbeJob`, a test-defined `PrintJob`; present and absent cases tested. Goes away with `RedisImport` once every installation has run it |
| `lib/thecore_background_jobs/schedules.rb:80` `class_name.safe_constantize` | Schedules | C | host contract: a `cron_for_*` Setting names a job class the host loads; the Dummy app's `ProbeScheduledJob`; missing class tested |
| `lib/thecore_background_jobs/admin_constraint.rb:7` `request.env["warden"]&.authenticate`; `warden` only in the Gemfile | Jobs monitor | — | gemspec bug: `warden` to be declared in the gemspec ([#12](https://github.com/gabrieletassoni/thecore_background_jobs/issues/12), maintainer 2026-12-12) |
| `lib/thecore_background_jobs/admin_constraint.rb:8` `user.respond_to?(:admin?)` | Jobs monitor | C | host contract (users in Warden's `:user` scope answer `admin?`): the tests' stub user |
| Mission Control's assets: `sprockets-rails` only in the Gemfile | Jobs monitor | C | host contract (BGJ-010, maintainer 2026-12-12): every host has Sprockets and importmap through thecore_ui_rails_admin; the Dummy app has both |

No dead branch (kind D) was found. `config/initializers/abilities.rb` names `CanCan::Ability`
unguarded: `cancancan` moved from the Gemfile to the gemspec at the adoption (a missing runtime
dependency is a gemspec bug).
