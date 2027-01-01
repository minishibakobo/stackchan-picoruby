require 'test/unit'
require 'tmpdir'
require 'stringio'
require 'fileutils'
require_relative '../check/ops'

class CheckOpsTest < Test::Unit::TestCase
  RAKEFILE = <<~RUBY
    task(:hang) { sh "sh", "-c", "sleep 60 & echo $! > grandchild.pid; wait" }
    task(:quick) { puts "finished \#{ENV["WORD"]}" }
  RUBY
  PICORAKE = File.expand_path("../build/picorake/picorake/bin/picorake", __dir__)

  def setup
    @dir = Dir.mktmpdir
    @logs = Dir.mktmpdir
    File.write(File.join(@dir, "Rakefile"), RAKEFILE)
    FileUtils.mkdir_p(File.join(@dir, "bin"))
    launcher = File.join(@dir, "bin", "picorake")
    File.write(launcher, "#!/bin/sh\nexec '#{PICORAKE}' \"$@\"\n")
    File.chmod(0o755, launcher)
    @ops = DeviceCheck::Ops.new(@logs)
  end

  def teardown
    FileUtils.rm_rf(@dir)
    FileUtils.rm_rf(@logs)
  end

  def quietly
    old = $stdout
    $stdout = StringIO.new
    yield
  ensure
    $stdout = old
  end

  def alive?(pid)
    Process.kill(0, pid)
    true
  rescue Errno::ESRCH
    false
  end

  def test_a_child_that_outlives_the_limit_is_stopped_with_its_whole_group
    t0 = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    ok, out, = quietly { @ops.rake(@dir, "hang", limit: 1) }
    elapsed = Process.clock_gettime(Process::CLOCK_MONOTONIC) - t0
    assert_false ok
    assert_operator elapsed, :<, 10
    assert out.end_with?("[check] stopped after 1 s\n"), out.inspect
    pid = Integer(File.read(File.join(@dir, "grandchild.pid")))
    50.times { break unless alive?(pid); Kernel.sleep(0.1) }
    assert_false alive?(pid)
    assert File.read(Dir[File.join(@logs, "*.log")].first).end_with?("[check] stopped after 1 s\n")
  end

  def test_a_child_that_ends_in_time_behaves_as_without_a_limit
    before = Thread.list.size
    ok, out, = quietly { @ops.rake(@dir, "quick", env: { "WORD" => "passed" }, limit: 30) }
    assert_true ok
    assert_match(/finished passed/, out)
    assert_no_match(/stopped after/, out)
    assert_equal before, Thread.list.size
  end

  def typed(*lines)
    old = $stdin
    read, write = IO.pipe
    lines.each { |line| write.puts(line) }
    write.close
    $stdin = read
    quietly { yield }
  ensure
    $stdin = old
    read&.close
  end

  def test_a_person_is_asked_again_until_the_answer_is_one_of_those_given
    assert_equal "r", typed("yes", "", "R") { @ops.prompt("見えた", %w[y n r]) }
    assert_equal "首が震えた", typed(" 首が震えた ") { @ops.ask("だめだった事") }
  end

  def test_a_closed_terminal_ends_the_question
    assert_raise(DeviceCheck::Stop) { typed { @ops.prompt("見えた", %w[y n]) } }
  end

  def test_the_wait_for_a_person_ends_with_enter
    typed("") { @ops.wait("準備ができたら") }
  end

  def test_the_work_done_meanwhile_ends_first_and_its_error_is_raised
    order = []
    assert_equal :done, @ops.meanwhile(-> { Kernel.sleep(0.05); order << :work }) { order << :block; :done }
    assert_equal %i[block work], order
    assert_raise(DeviceCheck::Stop) { @ops.meanwhile(-> { raise DeviceCheck::Stop, "no" }) { :done } }
  end
end
