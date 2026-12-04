# A host-style job, through ApplicationJob.
class ApplicationProbeJob < ApplicationJob
  queue_as { ThecoreBackgroundJobs.queue_name(:default) }

  def perform(path)
    File.open(path, "a") { |f| f.puts("ran") }
    raise "application probe failed"
  end
end
