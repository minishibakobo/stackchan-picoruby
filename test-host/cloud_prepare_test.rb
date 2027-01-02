require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'

module PicorakeEntry
  ROOT = File.expand_path('..', __dir__)
  TREE = 'vendor/picoruby'
  R2P2 = 'vendor/R2P2-ESP32'

  def setup
    @root = Dir.mktmpdir
    %w[bin tools check build_config build/picorake/picorake/bin].each { |dir| FileUtils.mkdir_p(File.join(@root, dir)) }
    FileUtils.cp(File.join(ROOT, 'bin/picorake'), File.join(@root, 'bin'))
    FileUtils.cp(File.join(ROOT, 'tools/pinned_tree.sh'), File.join(@root, 'tools'))
    config = File.join(@root, 'build_config/picorake.rb')
    File.write(config, '')
    [R2P2, TREE].each do |tree|
      tree = File.join(@root, tree)
      FileUtils.mkdir_p(tree)
      git('init', '-q', '-b', 'master', tree)
      commit(tree)
    end
    lock
    [R2P2, TREE].each { |tree| File.write(File.join(@root, tree, '.git/stackchan-pin'), head(tree)) }
    File.write(File.join(@root, 'build/picorake/stamp'), "#{git('hash-object', config)} #{head(TREE)}\n")
    ran = File.join(@root, 'build/picorake/picorake/bin/picorake')
    File.write(ran, "#!/bin/sh\necho ran\n")
    File.chmod(0o755, ran)
  end

  def teardown
    FileUtils.rm_rf(@root) if @root
  end

  def head(tree) = git('-C', File.join(@root, tree), 'rev-parse', 'HEAD')

  def lock
    File.write(File.join(@root, 'check/lock.yml'), "picoruby: #{head(TREE)}\n\nfirmware:\n  R2P2-ESP32: #{head(R2P2)}\n")
  end

  def commit(tree)
    git('-C', tree, '-c', 'user.name=t', '-c', 'user.email=t@example.com', '-c', 'commit.gpgsign=false', 'commit', '-q', '--allow-empty', '-m', 'next')
  end

  def git(*args)
    out, status = Open3.capture2('git', *args)
    assert status.success?
    out.strip
  end

  def flock?
    system('which', 'flock', out: File::NULL, err: File::NULL)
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
end

class PicorakeLocaleTest < Test::Unit::TestCase
  include PicorakeEntry

  def locale(env)
    File.write(File.join(@root, 'build/picorake/picorake/bin/picorake'), "#!/bin/sh\necho \"${LC_ALL:-}\"\n")
    finish(start(%w[-T], { 'LC_ALL' => nil, 'LC_CTYPE' => nil, 'LANG' => nil }.merge(env))).strip
  end

  def test_a_shell_without_a_locale_reads_utf_8
    assert_equal 'C.UTF-8', locale({})
    assert_equal 'C.UTF-8', locale('LANG' => '')
  end

  def test_the_locale_of_the_shell_stays
    assert_equal '', locale('LANG' => 'ja_JP.UTF-8')
    assert_equal 'en_US.UTF-8', locale('LC_ALL' => 'en_US.UTF-8')
  end
end

class PicorakeBuildTest < Test::Unit::TestCase
  include PicorakeEntry

  BUILD = <<~'SH'
    #!/bin/sh
    root=$(cd "$(dirname "$0")/.." && pwd)
    echo start >> "$root/log"
    mkdir -p "$root/build/picorake/picorake/bin"
    printf '#!/bin/sh\necho built\n' > "$root/build/picorake/picorake/bin/picorake"
    chmod +x "$root/build/picorake/picorake/bin/picorake"
    sleep "${BUILD_SECONDS:-1}"
    echo end >> "$root/log"
  SH

  def setup
    super
    @log = File.join(@root, 'log')
    File.write(File.join(@root, 'tools/picoruby_build.sh'), BUILD)
    File.chmod(0o755, File.join(@root, 'tools/picoruby_build.sh'))
  end

  def log
    File.exist?(@log) ? File.read(@log).split : []
  end

  def move_the_tree
    commit(File.join(@root, TREE))
    lock
    File.write(File.join(@root, TREE, '.git/stackchan-pin'), head(TREE))
  end

  def assert_builds_once(env = {})
    assert_equal ["built\n"] * 4, Array.new(4) { start(%w[test], env) }.map { |one| finish(one) }
    assert_equal %w[start end], log
  end

  def test_first_runs_at_once_build_once
    FileUtils.rm_rf(File.join(@root, 'build'))
    assert_builds_once
  end

  def test_runs_at_once_after_the_tree_moved_build_once
    move_the_tree
    assert_builds_once
  end

  def test_a_run_with_nothing_to_build_takes_no_lock
    File.open(File.join(@root, 'build/picorake.lock'), 'w') do |lock|
      lock.flock(File::LOCK_EX)
      assert_equal "ran\n", finish(start(%w[test]))
    end
  end

  def test_a_build_waits_for_the_one_before_it
    move_the_tree
    File.open(File.join(@root, 'build/picorake.lock'), 'w') do |lock|
      lock.flock(File::LOCK_EX)
      one = start(%w[test])
      assert_nil IO.select([one.last], nil, nil, 0.5)
      assert_empty log
      lock.flock(File::LOCK_UN)
      assert_equal "built\n", finish(one)
    end
  end

  def test_a_build_cut_short_starts_again
    FileUtils.rm_rf(File.join(@root, 'build'))
    pid = Process.spawn({ 'BUILD_SECONDS' => '60' }, File.join(@root, 'bin/picorake'), 'test', out: File::NULL, err: File::NULL, pgroup: true)
    sleep 0.05 until File.exist?(File.join(@root, 'build/picorake/picorake/bin/picorake')) && log == %w[start]
    Process.kill(:KILL, -pid)
    Process.wait(pid)
    assert_equal "built\n", finish(start(%w[test]))
    assert_equal %w[start start end], log
  end

  def test_trees_that_are_missing_are_fetched_once_and_a_fetch_cut_short_starts_again
    wanted = [R2P2, TREE].to_h { |tree| [tree, head(tree)] }
    FileUtils.mkdir_p(File.join(@root, 'upstream'))
    wanted.each_key { |tree| FileUtils.mv(File.join(@root, tree), File.join(@root, 'upstream', "#{File.basename(tree)}.git")) }
    FileUtils.rm_rf(File.join(@root, 'build'))
    env = { 'GIT_CONFIG_GLOBAL' => File::NULL, 'GIT_CONFIG_COUNT' => '2', 'GIT_CONFIG_KEY_0' => "url.file://#{@root}/upstream/.insteadOf", 'GIT_CONFIG_VALUE_0' => 'https://github.com/picoruby/',
            'GIT_CONFIG_KEY_1' => 'protocol.file.allow' }
    assert_equal '', finish(start(%w[test], env.merge('GIT_CONFIG_VALUE_1' => 'never')))
    assert_empty log
    assert_builds_once env.merge('GIT_CONFIG_VALUE_1' => 'always')
    wanted.each { |tree, sha| assert_equal sha, head(tree) }
  end

  def test_a_picoruby_named_from_outside_is_taken_as_it_is
    other = File.join(@root, 'other')
    FileUtils.mv(File.join(@root, TREE), other)
    assert_equal "ran\n", finish(start(%w[test], 'PICORUBY_ROOT' => other))
  end
end

class CloudPrepareTest < Test::Unit::TestCase
  include PicorakeEntry

  FREE = [%w[-T], %w[-n test], %w[rigor:check], %w[FOO=1 rigor:mcp], %w[theorems:check], %w[face:register_all_goldens], %w[vendor:setup], %w[picoruby:latest], %w[r2p2:boards]]
  BUILDS = [%w[test], %w[SUITE=pc picotest:run], %w[picotest:build], %w[r2p2:qemu_check], %w[aot:esp32], %w[qemu:setup], %w[rigor:check test], %w[a_new_task], []]

  def setup
    omit 'only the hook of a cloud session holds build/prepare.lock, and it needs the flock command, which this machine has not' unless flock?
    super
    @lock = File.open(File.join(@root, 'build/prepare.lock'), 'w')
  end

  def teardown
    @lock&.close
    super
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
end
