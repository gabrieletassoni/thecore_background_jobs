# Behaviour inventory: thecore_background_jobs

- **ATOM**: thecore_background_jobs, release line 3 (3.3.0)
- **Last full audit**: none
- **Seams**: [Jobs monitor](#jobs-monitor) · Queue names (not drafted) · Failure policy and hook (not drafted) · Schedules (not drafted) · Worker configuration and install generator (not drafted) · Redis import, first boot (not drafted) · Email setup (not drafted) · Abilities initializer (not drafted)

## Jobs monitor

Mission Control – Jobs mounted at `ThecoreBackgroundJobs.monitor_path` for admins only, and the old `/sidekiq` path redirecting to it. Entry points: `config/routes.rb`, `ThecoreBackgroundJobs::AdminConstraint.matches?` (`lib/thecore_background_jobs/admin_constraint.rb`), `ThecoreBackgroundJobs::MonitorController` (`app/controllers/thecore_background_jobs/monitor_controller.rb`, Mission Control's `base_controller_class`), the Mission Control settings in `lib/thecore_background_jobs/engine.rb` and `ThecoreBackgroundJobs.monitor_path` (`lib/thecore_background_jobs.rb`). Values below come from probes in the Dummy app on PostgreSQL (2026-12-05), except BGJ-010 (read only).

| id | risk | status | test |
| --- | --- | --- | --- |
| BGJ-001 | security | proposed | existing, not id-named: `test/jobs_monitor_test.rb` (anonymous, non-admin, admin only) |
| BGJ-002 | security | proposed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-003 | security | proposed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-004 | security | proposed | existing, not id-named: `test/jobs_monitor_test.rb` (no header case only) |
| BGJ-005 | other | proposed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-006 | data integrity | proposed | existing, not id-named: `test/jobs_monitor_test.rb` |
| BGJ-007 | host contract | proposed | existing, not id-named: `test/jobs_monitor_test.rb` (unset only) |
| BGJ-008 | host contract | proposed | existing, not id-named: `test/jobs_monitor_test.rb` (GET only) |
| BGJ-009 | host contract | proposed | |
| BGJ-010 | host contract | proposed | |

**Open questions**

1. BGJ-001: a user whose `admin?` returns a truthy non-boolean (`"yes"`) opens the monitor. (a) keep: Ruby truthiness, hosts' `admin?` is a boolean column; (b) require exactly `true`.
2. BGJ-001, BGJ-009: only Devise's `:user` scope is read; an admin signed in under another scope (`:admin`) is refused. (a) keep `:user` only; (b) make the scope configurable.
3. BGJ-002: anonymous visitors and non-admins get 404 (the route is hidden), not a sign-in redirect or 403. (a) keep 404; (b) redirect anonymous visitors to sign-in, 404 for non-admins; (c) 403 for both.
4. BGJ-008: the `/sidekiq` redirect answers every verb, drops the sub-path and the query string. (a) keep it for good; (b) delete it with `RedisImport` once every installation has run it; (c) delete it now.
5. BGJ-009 (Optional integration): the shipped code reads `request.env["warden"]` with a nil-guard, and the `warden` gem sits only in the Dummy app's Gemfile, not the gemspec. (a) kind C host contract: the Dummy app stubs the Warden env in `test/dummy/app/` instead of loading the gem; (b) declare `warden` in the gemspec (every host has it through Devise); (c) kind B: an extension point "current admin resolver" whose default reads Warden, filled by thecore_auth_commons.
6. BGJ-010: Mission Control needs the host's Sprockets and importmap (`sprockets-rails` sits only in the Dummy app's Gemfile). (a) host contract as written; (b) declare `sprockets-rails` in the gemspec.
7. The id prefix for this ATOM is `BGJ`. Keep it?

**BGJ-001 Who may open the monitor.** Given a request, when `AdminConstraint.matches?(request)` is called, then it returns `true` only when `request.env["warden"].authenticate(scope: :user)` returns a user whose `admin?` is truthy: `admin? == true` → `true`, `admin? == "yes"` → `true`, `admin? == false` → `false`, `admin? == nil` → `false`, a user without an `admin?` method → `false`, no signed-in user → `false`, no `warden` key in the env → `false`, an admin signed in only under the `:admin` scope → `false`. It always returns a boolean.

**BGJ-002 The router hides the monitor from non-admins.** Given an anonymous visitor or a signed-in user with `admin? == false`, when they `GET /jobs`, `GET /jobs/applications/dummy/failed/jobs` or `POST /jobs/applications/dummy/jobs/x/retry`, then each answers `404` and no job changes.

**BGJ-003 The monitor refuses non-admins without the route constraint.** Given Mission Control's controllers reached without the route constraint (`MissionControl::Jobs::QueuesController.action(:index)` called directly with a Rack env), when the visitor is anonymous or a non-admin, then the answer is `403`.

**BGJ-004 No HTTP basic auth.** Given a signed-in admin, when they `GET /jobs` with no `Authorization` header, then the page answers `200` (after Mission Control's redirects). An `Authorization: Basic` header changes nothing: an admin still gets `200`, an anonymous visitor still `404`.

**BGJ-005 Admins see queues, recurring tasks and failed jobs.** Given a signed-in admin, when a `ProbeJob` is enqueued on `ThecoreBackgroundJobs.queue_name(:default)` and they `GET /jobs`, then the page shows that queue name (`notset_default` when `COMPOSE_PROJECT_NAME` is unset). Given a dynamic recurring task `probe_every_hour`, `GET /jobs/applications/dummy/recurring_tasks` answers `200` and lists `probe_every_hour`. Given a failed `ProbeJob`, `GET /jobs/applications/dummy/failed/jobs` answers `200` and lists its `active_job_id`.

**BGJ-006 Admins retry or discard a failed job.** Given a failed `ProbeJob` and a signed-in admin, when they `POST /jobs/applications/dummy/jobs/<active_job_id>/retry`, then the answer is a redirect, no failed execution is left and the job has a ready execution. When they `POST …/<active_job_id>/discard` instead, the answer is a redirect and the job row is deleted.

**BGJ-007 Where the monitor lives.** Given `RAILS_RELATIVE_URL_ROOT`, when `ThecoreBackgroundJobs.monitor_path` is called, then: unset → `"/jobs"`, `""` → `"/jobs"`, `"/"` → `"/jobs"`, `"/app"` → `"/app/jobs"`, `"/app/"` → `"/app/jobs"`. thecore_ui_rails_admin's `active_job_monitor` frames this path.

**BGJ-008 The old Sidekiq path redirects to the monitor.** Given any visitor, when they request `/sidekiq`, `/sidekiq/`, `/sidekiq/retries`, `/sidekiq/recurring-jobs` or `/sidekiq?x=1` with `GET`, or `POST /sidekiq/queues`, then the answer is `301` to `http://www.example.com/jobs` (the monitor path, sub-path and query dropped). `/sidekiqfoo` answers `404`.

**BGJ-009 The host signs users in through Warden.** Given a host app, when the monitor checks a request, then it needs Warden's middleware in the Rack env (as Devise sets it, thecore_auth_commons) with the users in the `:user` scope, each responding to `admin?`. Without Warden in the env nobody, admins included, opens the monitor (BGJ-001).

**BGJ-010 The host provides Mission Control's assets.** Given a host app, when an admin opens the monitor, then its pages need the host's Sprockets asset pipeline and importmap, as the Dummy app has them (`sprockets-rails`, `app/assets/config/manifest.js`). Not probed without them.

## Optional integrations

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `request.env["warden"]&.authenticate` (`lib/thecore_background_jobs/admin_constraint.rb:7`); `warden` only in the Dummy app's Gemfile | Jobs monitor | proposed C (open question 5) | to confirm |
| `user.respond_to?(:admin?)` (`lib/thecore_background_jobs/admin_constraint.rb:8`) | Jobs monitor | C, host contract BGJ-009 | Dummy app stub user |
| Mission Control assets: `sprockets-rails` only in the Dummy app's Gemfile | Jobs monitor | open question 6 | to confirm |
| `name.to_s.safe_constantize` (`lib/thecore_background_jobs/redis_import.rb:150`) | Redis import | not classified | |
| `"IntegrationLog".safe_constantize` (`lib/thecore_background_jobs/redis_import.rb:207`) | Redis import | not classified | |
| `class_name.safe_constantize` (`lib/thecore_background_jobs/schedules.rb:80`) | Schedules | not classified | |
| `include CanCan::Ability` (`config/initializers/abilities.rb`), unguarded; `cancancan` only in the Dummy app's Gemfile | Abilities initializer | not classified | |
