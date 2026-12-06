require "open3"
require "rbconfig"
require "tmpdir"
require "timeout"

# For tests that need Solid Queue's real tables, or a real worker process (bin/jobs). Those tests
# can't run inside a transaction (the worker must see the rows), so they clean the tables instead.
module SolidQueueTestHelper
  DUMMY_ROOT = File.expand_path("../dummy", __dir__)
  # The knobs are unset unless a test sets them, whatever the environment running the tests.
  KNOBS_UNSET = { "THECORE_JOB_RETRIES" => nil, "THECORE_FAILED_JOBS_KEPT" => nil }.freeze

  def self.included(base)
    base.use_transactional_tests = false
  end

  def setup
    super
    # The test executor caches queries, and the worker changes the rows behind this connection.
    ActiveRecord::Base.connection_pool.disable_query_cache!
    clean_solid_queue!
    @tmpdir = Dir.mktmpdir("thecore_background_jobs")
  end

  def teardown
    clean_solid_queue!
    FileUtils.remove_entry(@tmpdir) if @tmpdir
    super
  end

  def clean_solid_queue!
    SolidQueue::Job.delete_all # every execution goes with it (foreign keys on delete cascade)
    SolidQueue::Process.delete_all
    ProbeRecord.delete_all
  end

  def tmp_path(name) = File.join(@tmpdir, name)

  # Enqueues through the real Solid Queue adapter, whatever the test environment's adapter.
  def with_solid_queue_adapter
    previous = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    yield
  ensure
    ActiveJob::Base.queue_adapter = previous
  end

  # Runs the dummy app's bin/jobs (the worker's command) with +env+ until the block returns true or
  # +timeout+ seconds pass, then stops it with TERM. Returns the worker's output.
  def run_worker(env: {}, timeout: 60)
    output = +""
    Open3.popen2e({ "RAILS_ENV" => "test" }.merge(KNOBS_UNSET, env), RbConfig.ruby, "bin/jobs", chdir: DUMMY_ROOT) do |stdin, out, wait|
      stdin.close
      reader = Thread.new { out.each_line { |line| output << line } }
      begin
        Timeout.timeout(timeout) { sleep 0.5 until yield }
      rescue Timeout::Error
        flunk "the worker didn't finish within #{timeout} s:\n#{output}"
      ensure
        Process.kill("TERM", wait.pid) rescue nil # rubocop:disable Style/RescueModifier
        wait.value
        reader.join(10)
      end
    end
    output
  end

  BOOT_APP_END = "-- end of the boot_app script --".freeze

  # Boots the dummy app in a fresh process with +env+ and runs +script+; returns [output, status].
  # The output stops where the script ends: what at_exit hooks print after it (SimpleCov's report on
  # the ATOM CI line, which reaches every process through RUBYOPT) is left out.
  def boot_app(script, env = {})
    output, status = Open3.capture2e({ "RAILS_ENV" => "test" }.merge(KNOBS_UNSET, env), RbConfig.ruby, "-e",
      "require './config/environment'\n#{script}\n$stdout.puts #{BOOT_APP_END.inspect}; $stdout.flush", chdir: DUMMY_ROOT)
    [output.split(/^#{Regexp.escape(BOOT_APP_END)}\n/).first.to_s, status]
  end

  def lines_of(path) = File.exist?(path) ? File.readlines(path, chomp: true) : []

  def failures_in(path) = lines_of(path).map { |line| JSON.parse(line) }
end
