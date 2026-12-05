# Queue names of this installation, "<COMPOSE_PROJECT_NAME>_<purpose>": the worker polls exactly
# these (config/solid_queue/queue.yml, from ThecoreBackgroundJobs.queue_names). A framework job left
# on the literal "default" queue would never run, so every Rails job gets a polled queue here.
Rails.application.config.active_storage.queues.analysis = ThecoreBackgroundJobs.queue_name(:storage_analysis)
Rails.application.config.active_storage.queues.purge = ThecoreBackgroundJobs.queue_name(:storage_purge)
# Variants and previews process the blob's content, like analysis; mirroring is plain upload work.
Rails.application.config.active_storage.queues.transform = ThecoreBackgroundJobs.queue_name(:storage_analysis)
Rails.application.config.active_storage.queues.preview_image = ThecoreBackgroundJobs.queue_name(:storage_analysis)
Rails.application.config.active_storage.queues.mirror = ThecoreBackgroundJobs.queue_name(:default)
Rails.application.config.action_mailbox.queues.incineration = ThecoreBackgroundJobs.queue_name(:mailbox_incinerate)
Rails.application.config.action_mailbox.queues.routing = ThecoreBackgroundJobs.queue_name(:mailbox_routing)
Rails.application.config.action_mailer.deliver_later_queue_name = ThecoreBackgroundJobs.queue_name(:mailers)
# Any job without its own queue_as (Turbo's broadcast jobs: turbo-rails has no queue setting, and it
# is always loaded through Mission Control) goes to the installation's _default queue, not "default".
ActiveSupport.on_load(:active_job) { self.default_queue_name = ThecoreBackgroundJobs.queue_name(:default) }
