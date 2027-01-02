require "fileutils"

module OneAtATime
  ROOT = File.expand_path("..", __dir__)
  LOCK = File.join(ROOT, "build", "making.lock")
  HELD = "STACKCHAN_MAKING"

  module_function

  def hold
    return yield if ENV[HELD] == LOCK
    FileUtils.mkdir_p(File.dirname(LOCK))
    File.open(LOCK, File::RDWR | File::CREAT) do |lock|
      unless lock.flock(File::LOCK_EX | File::LOCK_NB)
        warn "waiting for another build of this tree to finish"
        lock.flock(File::LOCK_EX)
      end
      ENV[HELD] = LOCK
      yield
    ensure
      ENV.delete(HELD)
    end
  end
end

if __FILE__ == $0
  OneAtATime.hold { system(*ARGV) }
  exit($?.exitstatus || 1)
end
