module ThecoreBackgroundJobs
  # One failed background job, as the failure handlers receive it (ThecoreBackgroundJobs.on_job_failure).
  # Only the job's identity, never its arguments, which can be huge or sensitive (a whole PDF once
  # filled a Thecore app's Redis):
  #
  # - job_name: the job class, or "Mailer#action" for a mail job (ActionMailer::MailDeliveryJob);
  # - queue: the queue name;
  # - job_id: the ActiveJob job id (the same one Solid Queue stores as active_job_id);
  # - global_ids: the GlobalID strings of the records among the arguments ("gid://app/Model/1"),
  #   the only part of the arguments that is passed on;
  # - error: the exception.
  JobFailure = Data.define(:job_name, :queue, :job_id, :global_ids, :error)

  class JobFailure
    MAIL_DELIVERY_JOB = "ActionMailer::MailDeliveryJob".freeze
    MAX_MESSAGE_LENGTH = 500

    # From a job's serialized form (ActiveJob::Base#serialize, or SolidQueue::Job#arguments).
    def self.from_job_data(data, error)
      data = data.to_h.stringify_keys
      arguments = Array(data["arguments"])
      new(
        job_name: name_from(data["job_class"].to_s, arguments),
        queue: data["queue_name"].to_s,
        job_id: data["job_id"].to_s,
        global_ids: global_ids_in(arguments),
        error: error
      )
    end

    # From an ActiveJob instance. serialize keeps the arguments as they were enqueued when they
    # couldn't be deserialized (ActiveJob::DeserializationError), so this never touches the database.
    def self.from_job(job, error)
      from_job_data(job.serialize, error)
    rescue StandardError
      new(job_name: job.class.name, queue: job.queue_name.to_s, job_id: job.job_id.to_s, global_ids: [], error: error)
    end

    def self.name_from(job_class, arguments)
      return job_class unless job_class == MAIL_DELIVERY_JOB && arguments.size >= 2

      "#{arguments[0]}##{arguments[1]}"
    end

    def self.global_ids_in(value)
      case value
      when Hash
        value.key?("_aj_globalid") ? [value["_aj_globalid"].to_s] : value.values.flat_map { |v| global_ids_in(v) }
      when Array then value.flat_map { |v| global_ids_in(v) }
      else []
      end
    end
    private_class_method :name_from, :global_ids_in

    # "ExceptionClass: message", cut to MAX_MESSAGE_LENGTH characters.
    def error_message
      "#{error.class}: #{error.message}".truncate(MAX_MESSAGE_LENGTH)
    end
  end
end
