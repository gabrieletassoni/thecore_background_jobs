# thecore_background_jobs — AI Context

## What this is

A Rails engine gem (Ruby) of the Thecore framework that wires **Sidekiq** into every Thecore host
app: Sidekiq, `sidekiq-scheduler` (cron jobs), `sidekiq-failures`, `redis-namespace`, and the Sidekiq
Web UI. Host apps get it through `thecore_backend_commons`, never declared directly. Part of the
framework documented at https://github.com/gabrieletassoni/thecore/tree/release/3.

## Key files

| File | Purpose |
|---|---|
| `lib/thecore_background_jobs.rb` | Requires Sidekiq and friends; `email_setup` (SMTP options from `ThecoreSettings ns: :smtp`), `update_cron_schedules` |
| `config/routes.rb` | Mounts `Sidekiq::Web` at `<RAILS_RELATIVE_URL_ROOT>/sidekiq`, admins only (`authenticate :user, ->(u) { u.admin? }`) |
| `config/initializers/after_initialize.rb` | Loads cron schedules at boot; adds `ThecoreBackgroundSettingsConcern` to `ThecoreSettings::Setting` |
| `config/initializers/concern_thecore_settings.rb` | Saving a Setting in `ns: "schedules"` reloads the Sidekiq cron schedules, no restart needed (the callback `reload_schedules` is private: never API, private ticket 6314) |
| `config/initializers/queues_config.rb` | ActiveStorage, ActionMailbox and mailer queues named `<COMPOSE_PROJECT_NAME>_<purpose>` (`notset_` when unset) |
| `app/workers/demo_worker.rb` | Example worker on queue `<COMPOSE_PROJECT_NAME>_default`, `retry: false` |

## Conventions

- Queue names always start with `ENV["COMPOSE_PROJECT_NAME"]`, so several installations can share
  one Redis.
- Cron schedules live in `ThecoreSettings` (`ns: "schedules"`, key `cron_for_<job_name>`), editable
  from RailsAdmin at runtime.
- The production `queue_adapter = :sidekiq` is not set here: `thecore_backend_commons` imposes it.

## Running tests

The suite is the generated engine skeleton: `test/thecore_background_jobs_test.rb` plus a dummy
app under `test/dummy`, run with `bin/test`. Tests run on **PostgreSQL only**, never SQLite, like
every Thecore gem. Add a test with any change. The skeleton needs `sqlite3`, which the devcontainer doesn't
install, so behaviour tests are self-contained Minitest files needing no dummy app or database:
`test/concern_thecore_settings_test.rb` and `test/gemspec_dependencies_test.rb` (the Sidekiq floor) (run with `ruby -Itest <file>` inside any bundle that has
`activesupport`, e.g. the host's).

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
