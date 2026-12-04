# Every Thecore app runs its jobs on Solid Queue in production, in the app's own PostgreSQL database,
# with a separate worker container running bin/jobs (thecore ADR 0017). Development stays on :async
# and test on the app's own choice (:test), so neither needs a worker. A host that really wants
# another production adapter overrides it after this initializer.
Rails.application.config.active_job.queue_adapter = :solid_queue if Rails.env.production?
