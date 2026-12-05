This is part of Thecore framework: https://github.com/gabrieletassoni/thecore/tree/release/3

## Installing in a host

After adding the gem, run once in the host and commit the result:

```bash
bin/rails generate thecore_background_jobs:install
```

It writes `bin/jobs` (executable), Solid Queue's standard script: the worker container's command.
The queues and processes come from this gem's `config/solid_queue/queue.yml`.

It also adds `config.thecore_background_jobs.redis_import_at_boot = false` to
`config/environments/test.rb` (once; nothing if the file is missing). That setting, on by default,
decides whether the boot runs the first-boot Redis import: off in tests, a test boot with the
development `REDIS_URL` never moves that Redis's jobs into the test database. A host installed with
an earlier version runs the generator again (answer `n` to keep its `bin/jobs`) or adds the line by
hand. `rails thecore_background_jobs:redis_import` runs the import whatever the setting.
