# Behaviour inventory: thecore_background_jobs

- **ATOM**: thecore_background_jobs, release line 3 (3.4.0)
- **Last full audit**: none
- **Seams**: Jobs monitor (not drafted) · Queue names (not drafted) · Failure policy and hook (not drafted) · Schedules (not drafted) · Worker configuration and install generator (not drafted) · Redis import, first boot (not drafted) · Email setup (not drafted) · Abilities initializer (not drafted)

The functional description of this ATOM and its test backlog (thecore ADR 0013). Entries are
drafted and confirmed seam by seam with the `behaviour-inventory` skill (thecore-skills plugin);
only `confirmed` entries drive `/tdd`, and test names start with the entry id (prefix `BGJ-`, to
confirm with the Jobs monitor draft). Inventory, tests and code change in the same commit.

The Jobs monitor seam has a draft awaiting confirmation on the branch `inventory/draft-jobs-monitor`
(entries BGJ-001 to BGJ-010 and its open questions 1-7): it is rebased onto this file when confirmed.

## Optional integrations

Every guard on a constant outside the gemspec's dependency closure, classified at the ATOM test
standard adoption (thecore_background_jobs#10, 2026-12-06) per thecore ADR 0014.

| guard | seam | kind | action |
| --- | --- | --- | --- |
| `lib/thecore_background_jobs/redis_import.rb:207` `"IntegrationLog".safe_constantize` | Redis import, first boot | C | host contract (`severity`, `description`, `data`; myapp-acme): the Dummy app has the `integration_logs` table, the test defines the model; present and absent cases tested |
| `lib/thecore_background_jobs/redis_import.rb:150` `active_job_class` (`safe_constantize` of a payload's job class and of `NATIVE_WORKERS`' `PrintJob`, `ImportItemCodesFromXlsJob`) | Redis import, first boot | C | host contract: the job classes the host loads (its own and its ATOMs', thecore_print_commons and thecore-example-items-importer for the native workers, mapped by name); the Dummy app's `ProbeJob`, a test-defined `PrintJob`; present and absent cases tested. Goes away with `RedisImport` once every installation has run it |
| `lib/thecore_background_jobs/schedules.rb:80` `class_name.safe_constantize` | Schedules | C | host contract: a `cron_for_*` Setting names a job class the host loads; the Dummy app's `ProbeScheduledJob`; missing class tested |
| `lib/thecore_background_jobs/admin_constraint.rb:7` `request.env["warden"]&.authenticate`; `warden` only in the Gemfile | Jobs monitor | C (proposed) | open question 5 of the Jobs monitor draft (C as a Dummy app stub / declare `warden` / extension point) |
| `lib/thecore_background_jobs/admin_constraint.rb:8` `user.respond_to?(:admin?)` | Jobs monitor | C | host contract (users in Warden's `:user` scope answer `admin?`): the tests' stub user |
| Mission Control's assets: `sprockets-rails` only in the Gemfile | Jobs monitor | C (proposed) | open question 6 of the Jobs monitor draft (host contract / declare `sprockets-rails`) |

No dead branch (kind D) was found. `config/initializers/abilities.rb` names `CanCan::Ability`
unguarded: `cancancan` moved from the Gemfile to the gemspec at the adoption (a missing runtime
dependency is a gemspec bug).
