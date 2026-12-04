# Failed jobs are reported through one hook, kept capped, and not retried by default

**Status**: accepted (2026-12-04, thecore_background_jobs#6). Moves here from `thecore_backend_commons` ADRs 0001 and 0002 together with the runtime (thecore ADR 0017: Solid Queue replaces Sidekiq on release/3 in one step).

`thecore_backend_commons` imposed the production queue adapter (its ADR 0001) and the failure policy (its ADR 0002: no retries, one failure kept, every failure logged without its arguments, both knobs from the environment), while this gem owned the runtime they configured. With Solid Queue the policy is written against ActiveJob rather than Sidekiq, so it lives here, next to the runtime, and the two gems are released together.

**Decision**:

- **Adapter**: production runs `:solid_queue` (`config/initializers/queue_adapter.rb`); development keeps `:async` and test the app's own choice. Solid Queue's tables are created by this gem's migration in the app's own database; finished jobs are deleted at once (`preserve_finished_jobs: false`). The worker configuration (`config/solid_queue/queue.yml`: one dispatcher, one worker polling the installation's queues by exact name every second, one scheduler for dynamic tasks) ships with the gem and is used unless the host has its own.
- **One failure hook**: `ThecoreBackgroundJobs.on_job_failure(handler)` registers a callable that receives a `ThecoreBackgroundJobs::JobFailure` (job class or `Mailer#action`, queue, job id, GlobalIDs, error; never the arguments) once per job that finally fails. `DiscardedJobLogger` is registered by the engine and writes one Rails log line; a host adds its own handler (e.g. its `JobFailureLog`) from an initializer. A handler that raises is logged and skipped, and the job's error is always re-raised, so Solid Queue keeps the failed execution.
- **Where failures are caught**: `ThecoreBackgroundJobs::FailureRecording` is prepended to `ActiveJob::Base`, so every job is covered: the host's `ApplicationJob` subclasses, `ActionMailer::MailDeliveryJob`, and the ATOMs' jobs, which inherit from `ActiveJob::Base`. It wraps `perform_now`, not `perform` (an `around_perform`): what leaves `perform_now` is the job's final failure, after any `retry_on` has used its attempts, and it includes `ActiveJob::DeserializationError`, which ActiveJob raises before the perform callbacks. An `around_perform` would report every retried attempt and miss deserialization errors. Jobs killed with their worker are reported from Solid Queue's `fail_many_claimed.solid_queue` event (`KilledJobs`).
- **Environment knobs**, read at boot by `ThecoreBackgroundJobs::JobFailurePolicy`, same names and validation as before:

| Variable | Unset or blank | Valid value | Effect |
| --- | --- | --- | --- |
| `THECORE_JOB_RETRIES` | `0`: no retry | whole number N >= 0 | N > 0 adds one `retry_on StandardError, attempts: N + 1, wait: :polynomially_longer` to `ActiveJob::Base` |
| `THECORE_FAILED_JOBS_KEPT` | `1` | whole number N >= 1 | after each failure only the latest N failed executions (and their jobs) stay in `solid_queue_failed_executions` |

  Any other value raises `JobFailurePolicy::InvalidValue` and the app refuses to boot, web and worker alike. Both containers need the same values.
- Hosts never write `retry_on` themselves: the only retry is the one this gem applies.

## Considered options

- **`around_perform` on `ApplicationJob` and `MailDeliveryJob`** (Solid Queue's README): misses the ATOMs' jobs, reports each retried attempt, and never sees a deserialization error.
- **ActiveJob's `after_discard`**: called once per final failure too, but also for jobs a `discard_on` drops on purpose (Rails' own storage jobs do), and an exception raised by one of its blocks replaces the job's error.
- **Pruning inside the hook**: the failed execution is written only after the job's exception leaves ActiveJob, so the hook can't count it; pruning runs after Solid Queue commits each failed execution instead.

## Consequences

- At most `THECORE_FAILED_JOBS_KEPT` failed jobs, arguments included, stay in the database; the jobs monitor shows them.
- A handler sees no arguments: a host that needs to know which record failed reads `global_ids`.
- Covered by `test/job_failure_hook_test.rb`, `test/job_failure_policy_boot_test.rb`, `test/killed_jobs_test.rb` and `test/worker_test.rb` (real `bin/jobs` workers on PostgreSQL).
