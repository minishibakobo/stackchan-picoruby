require 'test/unit'
require 'fileutils'
require 'open3'
require 'rbconfig'
require 'timeout'
require 'tmpdir'

class OneAtATimeTest < Test::Unit::TestCase
  TOOL = File.expand_path('../tools/one_at_a_time.rb', __dir__)

  def setup
    @root = File.realpath(Dir.mktmpdir)
    FileUtils.mkdir(File.join(@root, 'tools'))
    FileUtils.cp(TOOL, File.join(@root, 'tools'))
    @tool = File.join(@root, 'tools/one_at_a_time.rb')
    @log = File.join(@root, 'log')
  end

  def teardown
    FileUtils.rm_rf(@root)
  end

  def start(*command)
    Process.spawn({ 'STACKCHAN_MAKING' => nil }, RbConfig.ruby, '--disable=gems', @tool, *command, err: File::NULL, pgroup: true)
  end

  def status(pid) = Timeout.timeout(20) { Process.wait2(pid).last.exitstatus }
  def log = File.exist?(@log) ? File.read(@log).split : []

  def test_what_is_missing_is_made_once_however_many_want_it
    make = "[ -e #{@root}/made ] || { echo start >> #{@log}; sleep 0.3; touch #{@root}/made; echo end >> #{@log}; }"
    assert_equal [0] * 4, Array.new(4) { start('sh', '-c', make) }.map { |pid| status(pid) }
    assert_equal %w[start end], log
  end

  def test_what_a_holder_starts_does_not_wait_for_it
    assert_equal 0, status(start(RbConfig.ruby, '--disable=gems', @tool, 'sh', '-c', "echo inner >> #{@log}"))
    assert_equal %w[inner], log
  end

  def test_the_lock_of_another_tree_is_not_taken_for_this_one
    held = File.join(@root, 'build/making.lock')
    FileUtils.mkdir_p(File.dirname(held))
    File.open(held, 'w') do |lock|
      lock.flock(File::LOCK_EX)
      pid = Process.spawn({ 'STACKCHAN_MAKING' => '/elsewhere/build/making.lock' }, RbConfig.ruby, '--disable=gems', @tool, 'sh', '-c', "echo late >> #{@log}", err: File::NULL)
      sleep 0.5
      assert_empty log
      lock.flock(File::LOCK_UN)
      assert_equal 0, status(pid)
    end
    assert_equal %w[late], log
  end

  def test_a_failure_is_passed_on_and_frees_the_next
    assert_equal 3, status(start('sh', '-c', 'exit 3'))
    assert_equal 0, status(start('true'))
  end

  def test_a_holder_that_was_killed_frees_the_next
    pid = start('sh', '-c', "echo start >> #{@log}; sleep 60")
    Timeout.timeout(20) { sleep 0.05 until log == %w[start] }
    Process.kill(:KILL, -pid)
    Process.wait(pid)
    assert_equal 0, status(start('true'))
  end
end
