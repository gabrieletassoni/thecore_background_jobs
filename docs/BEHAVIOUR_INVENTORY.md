# Behaviour inventory: thecore_background_jobs

- **ATOM**: thecore_background_jobs, release line 3 (3.4.0)
- **Last full audit**: none
- **Seams**: [Jobs monitor](#jobs-monitor) (confirmed, #11 #12) · [Queue names](#queue-names) (confirmed) · Failure policy and hook (not drafted) · Schedules (not drafted) · Worker configuration and install generator (not drafted) · Redis import, first boot (not drafted) · Email setup (not drafted) · Abilities initializer (not drafted)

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
