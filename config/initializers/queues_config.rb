# Queue names of this installation, "<COMPOSE_PROJECT_NAME>_<purpose>": the worker polls exactly
# these (config/solid_queue/queue.yml, from ThecoreBackgroundJobs.queue_names).
Rails.application.config.active_storage.queues.analysis = ThecoreBackgroundJobs.queue_name(:storage_analysis)
Rails.application.config.active_storage.queues.purge = ThecoreBackgroundJobs.queue_name(:storage_purge)
Rails.application.config.action_mailbox.queues.incineration = ThecoreBackgroundJobs.queue_name(:mailbox_incinerate)
Rails.application.config.action_mailbox.queues.routing = ThecoreBackgroundJobs.queue_name(:mailbox_routing)
Rails.application.config.action_mailer.deliver_later_queue_name = ThecoreBackgroundJobs.queue_name(:mailers)
