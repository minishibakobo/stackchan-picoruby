require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'

class PinnedTreeTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  PLAIN = { 'GIT_AUTHOR_NAME' => 't', 'GIT_AUTHOR_EMAIL' => 't@example.invalid', 'GIT_COMMITTER_NAME' => 't', 'GIT_COMMITTER_EMAIL' => 't@example.invalid',
            'GIT_CONFIG_GLOBAL' => File::NULL, 'GIT_CONFIG_NOSYSTEM' => '1' }.freeze

  def setup
    @dir = Dir.mktmpdir
    FileUtils.mkdir_p(%w[tools check vendor].map { |name| File.join(@dir, name) })
    %w[pinned_tree.sh picoruby_latest.sh].each { |name| FileUtils.cp(File.join(ROOT, 'tools', name), File.join(@dir, 'tools')) }
    @env = PLAIN.merge('GIT_CONFIG_COUNT' => '2', 'GIT_CONFIG_KEY_0' => "url.file://#{@dir}/upstream/.insteadOf", 'GIT_CONFIG_VALUE_0' => 'https://github.com/picoruby/',
                       'GIT_CONFIG_KEY_1' => 'protocol.file.allow', 'GIT_CONFIG_VALUE_1' => 'always')
    @mruby = upstream('mruby')
    @up = upstream('picoruby')
    git(@up, 'submodule', '--quiet', 'add', 'https://github.com/picoruby/mruby.git', 'mruby')
    FileUtils.mkdir_p(File.join(@up, 'build'))
    File.write(File.join(@up, 'build/.gitignore'), "*\n!.gitignore\n")
    File.write(File.join(@up, '.gitignore'), "/bin/\n")
    @first = commit(@up, 'one')
    @r2p2 = upstream('R2P2-ESP32')
    @tree = File.join(@dir, 'vendor/picoruby')
    lock(@first)
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def git(dir, *args)
    out, status = Open3.capture2e(@env, 'git', '-C', dir, *args)
    assert status.success?, out
    out.strip
  end

  def commit(repo, text)
    File.write(File.join(repo, 'file'), text)
    git(repo, 'add', '-A')
    git(repo, 'commit', '-q', '-m', text)
    git(repo, 'rev-parse', 'HEAD')
  end

  def upstream(name)
    repo = File.join(@dir, 'upstream', "#{name}.git")
    FileUtils.mkdir_p(repo)
    git(repo, 'init', '-q', '-b', 'master')
    commit(repo, 'zero')
    repo
  end

  def lock(sha)
    File.write(File.join(@dir, 'check/lock.yml'), "# one line\npicoruby: #{sha}   # kept\n\nfirmware:\n  R2P2-ESP32: #{git(@r2p2, 'rev-parse', 'HEAD')}  # master\n  repos:\n    picoruby-scservo: #{'a' * 40}\n")
  end

  def run_tool(name, *args)
    out, status = Open3.capture2e(@env, File.join(@dir, 'tools', name), *args)
    [status.success?, out]
  end

  def pin(*args) = run_tool('pinned_tree.sh', *args)

  def pinned!
    ok, out = pin('picoruby', @tree)
    assert ok, out
    out
  end

  def head = git(@tree, 'rev-parse', 'HEAD')

  def test_a_missing_tree_is_cloned_whole_at_the_commit_of_the_lock
    commit(@up, 'two')
    assert_equal false, pin('--check', 'picoruby', @tree).first
    pinned!
    assert_equal @first, head
    assert_path_exist File.join(@tree, 'mruby/file')
    assert_equal true, pin('--check', 'picoruby', @tree).first
    assert_empty pinned!
  end

  def test_another_commit_in_the_lock_moves_the_tree_and_drops_what_was_built
    pinned!
    sub = commit(@mruby, 'newer')
    git(File.join(@up, 'mruby'), 'fetch', '-q')
    git(File.join(@up, 'mruby'), 'checkout', '-q', sub)
    second = commit(@up, 'two')
    lock(second)
    stale = File.join(@dir, 'elsewhere')
    FileUtils.mkdir_p([File.join(@tree, 'bin'), File.join(@tree, 'build/host'), File.join(@tree, 'build/repos/esp32-picoruby/gem'), stale])
    git(File.join(@tree, 'build/repos/esp32-picoruby/gem'), 'init', '-q')
    %w[bin/mrbc build/host/mrbc].each { |built| File.write(File.join(@tree, built), '') }
    assert pin('picoruby', @tree, stale).first
    assert_equal second, head
    assert_equal sub, git(File.join(@tree, 'mruby'), 'rev-parse', 'HEAD')
    [File.join(@tree, 'bin'), File.join(@tree, 'build/host'), stale].each { |gone| assert_path_not_exist gone }
    assert_path_exist File.join(@tree, 'build/repos/esp32-picoruby/gem/.git')
    assert_empty git(@tree, 'status', '--porcelain')
    lock(commit(@up, 'three'))
    pinned!
    assert_equal git(@up, 'rev-parse', 'HEAD'), head
  end

  def test_a_tree_with_edits_stays
    pinned!
    File.write(File.join(@tree, 'file'), 'mine')
    lock(commit(@up, 'two'))
    ok, out = pin('picoruby', @tree)
    assert_equal false, ok
    assert_match(/has edits/, out)
    assert_equal [@first, 'mine'], [head, File.read(File.join(@tree, 'file'))]
  end

  def test_a_commit_no_branch_holds_stays_until_it_has_a_name
    pinned!
    mine = commit(@tree, 'mine')
    lock(commit(@up, 'two'))
    ok, out = pin('picoruby', @tree)
    assert_equal false, ok
    assert_match(/no branch holds #{mine}/, out)
    assert_equal mine, head
    git(@tree, 'branch', 'mine')
    pinned!
    assert_equal mine, git(@tree, 'rev-parse', 'mine')
  end

  def test_a_move_cut_short_is_done_again
    pinned!
    FileUtils.rm_rf(File.join(@tree, 'mruby'))
    FileUtils.mkdir_p(File.join(@tree, 'mruby'))
    File.delete(File.join(@tree, '.git/stackchan-pin'))
    assert_equal false, pin('--check', 'picoruby', @tree).first
    pinned!
    assert_path_exist File.join(@tree, 'mruby/file')
  end

  def test_a_tree_of_another_origin_takes_upstreams
    fork = File.join(@dir, 'fork')
    git(@dir, 'clone', '-q', @up, fork)
    commit(fork, 'of the fork')
    git(@dir, 'clone', '-q', fork, @tree)
    second = commit(@up, 'two')
    lock(second)
    pinned!
    assert_equal second, head
    assert_equal 'https://github.com/picoruby/picoruby.git', git(@tree, 'config', 'remote.origin.url')
  end

  def test_the_picoruby_inside_r2p2_esp32_is_neither_fetched_nor_a_change
    git(@r2p2, 'submodule', '--quiet', 'add', 'https://github.com/picoruby/picoruby.git', 'components/picoruby-esp32/picoruby')
    commit(@r2p2, 'with picoruby')
    lock(@first)
    tree = File.join(@dir, 'vendor/R2P2-ESP32')
    assert pin('R2P2-ESP32', tree).first
    inside = File.join(tree, 'components/picoruby-esp32/picoruby')
    assert_empty Dir.children(inside)
    git(tree, 'submodule', '--quiet', 'update', '--init')
    git(inside, 'checkout', '-q', 'HEAD~1')
    assert_empty git(tree, 'status', '--porcelain')
  end

  def test_a_lock_without_one_commit_is_an_error
    lock('master')
    ok, out = pin('picoruby', @tree)
    assert_equal false, ok
    assert_match(/names no one commit of picoruby/, out)
    assert_path_not_exist @tree
  end

  def test_the_newest_commit_is_written_into_the_lock_and_nothing_else_moves
    pinned!
    path = File.join(@dir, 'check/lock.yml')
    before = File.read(path)
    assert_match(/#{@first} is the newest/, run_tool('picoruby_latest.sh').last)
    assert_equal before, File.read(path)
    second = commit(@up, 'two')
    ok, out = run_tool('picoruby_latest.sh')
    assert ok, out
    assert_match(%r{compare/#{@first}\.\.\.#{second}}, out)
    assert_equal before.sub(@first, second), File.read(path)
    assert_equal @first, head
  end

  def test_a_github_that_does_not_answer_leaves_the_lock
    before = File.read(File.join(@dir, 'check/lock.yml'))
    FileUtils.rm_rf(@up)
    assert_equal false, run_tool('picoruby_latest.sh').first
    assert_equal before, File.read(File.join(@dir, 'check/lock.yml'))
  end
end
