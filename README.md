This is part of Thecore framework: https://github.com/gabrieletassoni/thecore/tree/release/3

## Installing in a host

After adding the gem, run once in the host and commit the result:

```bash
bin/rails generate thecore_background_jobs:install
```

It writes `bin/jobs` (executable), Solid Queue's standard script: the worker container's command.
The queues and processes come from this gem's `config/solid_queue/queue.yml`.
