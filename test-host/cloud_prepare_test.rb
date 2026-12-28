require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'

class CloudPrepareTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  TREE = 'vendor/R2P2-ESP32/components/picoruby-esp32/picoruby'
  FREE = [%w[-T], %w[-n test], %w[rigor:check], %w[FOO=1 rigor:mcp], %w[theorems:check], %w[face:register_all_goldens], %w[vendor:setup], %w[r2p2:boards]]
  BUILDS = [%w[test], %w[SUITE=pc picotest:run], %w[picotest:build], %w[r2p2:qemu_check], %w[aot:esp32], %w[qemu:setup], %w[rigor:check test], %w[a_new_task], []]

  def setup
    omit 'flock is not on this machine' unless system('which', 'flock', out: File::NULL, err: File::NULL)
    @root = Dir.mktmpdir
    %W[bin build_config build/picorake/picorake/bin #{TREE}].each { |dir| FileUtils.mkdir_p(File.join(@root, dir)) }
    FileUtils.cp(File.join(ROOT, 'bin/picorake'), File.join(@root, 'bin'))
    config = File.join(@root, 'build_config/picorake.rb')
    File.write(config, '')
    tree = File.join(@root, TREE)
    git('init', '-q', tree)
    git('-C', tree, '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', 'commit', '-q', '--allow-empty', '-m', 'tree')
    File.write(File.join(@root, 'build/picorake/stamp'), "#{git('hash-object', config)} #{git('-C', tree, 'rev-parse', 'HEAD')}\n")
    ran = File.join(@root, 'build/picorake/picorake/bin/picorake')
    File.write(ran, "#!/bin/sh\necho ran\n")
    File.chmod(0o755, ran)
    @lock = File.open(File.join(@root, 'build/prepare.lock'), 'w')
  end

  def teardown
    @lock&.close
    FileUtils.rm_rf(@root) if @root
  end

  def git(*args)
    out, status = Open3.capture2('git', *args)
    assert status.success?
    out.strip
  end

  def start(args, env = {})
    out, writer = IO.pipe
    pid = Process.spawn({ 'STACKCHAN_PREPARING' => nil }.merge(env), File.join(@root, 'bin/picorake'), *args, out: writer, err: File::NULL)
    writer.close
    [pid, out]
  end

  def finish((pid, out))
    Process.wait(pid)
    out.read
  end

  def test_a_command_that_builds_nothing_runs_beside_the_hook
    @lock.flock(File::LOCK_EX)
    FREE.each { |args| assert_equal "ran\n", finish(start(args)), args.inspect }
  end

  def test_a_build_waits_for_the_hook_and_then_runs
    @lock.flock(File::LOCK_EX)
    started = BUILDS.map { |args| start(args) }
    assert_nil IO.select(started.map(&:last), nil, nil, 1)
    @lock.flock(File::LOCK_UN)
    assert_equal ["ran\n"] * BUILDS.size, started.map { |one| finish(one) }
  end

  def test_the_build_of_the_hook_does_not_wait_for_itself
    @lock.flock(File::LOCK_EX)
    assert_equal "ran\n", finish(start(%w[r2p2:qemu_check], 'STACKCHAN_PREPARING' => '1'))
  end

  def test_the_hook_does_not_start_beside_a_build
    File.delete(@lock.path)
    File.write(File.join(@root, 'build/picorake/picorake/bin/picorake'), "#!/bin/sh\necho ran\nread _\n")
    keyboard, typist = IO.pipe
    out, writer = IO.pipe
    pid = Process.spawn(File.join(@root, 'bin/picorake'), 'test', in: keyboard, out: writer)
    assert_equal "ran\n", out.gets
    @lock.reopen(@lock.path, 'a')
    assert_equal false, @lock.flock(File::LOCK_EX | File::LOCK_NB)
    typist.puts
    Process.wait(pid)
    assert_equal 0, @lock.flock(File::LOCK_EX | File::LOCK_NB)
  end

  def test_every_command_waits_while_the_trees_move
    FREE.first(3).each do |args|
      File.open(File.join(@root, 'build/picorake.lock'), 'w') do |trees|
        trees.flock(File::LOCK_EX)
        one = start(args)
        assert_nil IO.select([one.last], nil, nil, 0.3)
        trees.flock(File::LOCK_UN)
        assert_equal "ran\n", finish(one)
      end
    end
  end
end
