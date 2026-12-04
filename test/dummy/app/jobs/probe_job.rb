# A job as the ATOMs write them: straight from ActiveJob::Base, never the host's ApplicationJob.
# Appends a line to +path+ on each execution; raises when +fail+ is true.
class ProbeJob < ActiveJob::Base
  queue_as { ThecoreBackgroundJobs.queue_name(:default) }

  def perform(path, record = nil, fail: false)
    File.open(path, "a") { |f| f.puts("ran #{record&.to_global_id}") }
    raise "probe failed" if fail
  end
end
