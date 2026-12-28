require "etc"
require "tempfile"

module JobPool
  Job = Struct.new(:name, :body, :reads)
  Result = Struct.new(:name, :ok, :out, :seconds)

  module_function

  def run(jobs, size: Etc.nprocessors)
    waiting = jobs.dup
    running = {}
    results = {}
    until waiting.empty? && running.empty?
      while running.size < size && (job = waiting.shift)
        out = Tempfile.new("job")
        running[start(job, out)] = [job, out, now]
      end
      pid, status = Process.wait2
      job, out, started = running.delete(pid)
      results[job] = Result.new(job.name, status.success?, File.read(out.path, encoding: "UTF-8").scrub, now - started)
      out.close!
    end
    results.values_at(*jobs)
  end

  def start(job, out)
    $stdout.flush
    fork do
      ok = false
      begin
        $stdout.reopen(out)
        $stderr.reopen(out)
        ok = job.body.call
      rescue Exception => e
        $stderr.puts e.full_message(highlight: false)
      ensure
        $stdout.flush
        exit!(ok ? 0 : 1)
      end
    end
  end

  def now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
end
