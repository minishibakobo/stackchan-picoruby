require 'test/unit'
require 'fileutils'
require 'tmpdir'
require 'release_sync'

class ReleaseSyncTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  Done = Struct.new(:good) { def success? = good }

  def setup
    @origin = Dir.mktmpdir
    @root = Dir.mktmpdir
    @failing = []
    @asked = []
    git(@origin, 'init', '-q', '--bare', '-b', 'main')
    git(@root, 'init', '-q', '-b', 'main')
    git(@root, 'remote', 'add', 'origin', @origin)
    ReleaseSync::PLACES.each_key { |path| write(path, File.read(File.join(ROOT, path))) }
    write('VERSION', "1.2.3\n")
    write('check/lock.yml', "firmware:\n  app: a\n")
    write('release/needs.yml', "\"1.2.3\":\n  - {what: 声を決める, done: true}\n")
    commit
    passed('verdict' => 'pass')
    commit
  end

  def teardown = FileUtils.rm_rf([@origin, @root])

  def git(dir, *args) = assert(system('git', '-C', dir, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', *args, out: File::NULL, err: File::NULL))

  def write(path, text)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), text)
  end

  def commit
    git(@root, 'add', '.')
    git(@root, 'commit', '-qm', 'one', '--allow-empty')
    git(@root, 'push', '-q', 'origin', 'main')
  end

  def passed(more)
    head = IO.popen(['git', '-C', @root, 'rev-parse', 'HEAD'], &:read).strip
    write('check/results/20270101-000000.json', JSON.generate({ 'stamp' => '20270101-000000', 'sheet' => { 'root' => head }, 'waived' => {} }.merge(more)))
  end

  def behind(version = '1.2.3')
    run = lambda do |*argv|
      @asked << argv
      ["said\n", Done.new(@failing.none? { |word| argv.join(' ').include?(word) })]
    end
    ReleaseSync.new(root: @root, version: version, run: run).findings.reject(&:ok).to_h { |f| [f.name, f.detail] }
  end

  def test_everything_in_step_is_ready
    assert_equal({}, behind)
    assert_equal ReleaseSync::RULES.size + 1, @asked.size
  end

  def test_the_number_is_the_one_in_the_file_and_not_yet_used
    assert_equal ['版の番号'], behind('1.2.4').keys
    assert_match(/VERSIONは1\.2\.3/, behind('1.2.4')['版の番号'])
    assert_match(/形で書く/, behind('v1.2.3')['版の番号'])
    git(@root, 'tag', 'v1.2.3')
    assert_match(/もうある/, behind['版の番号'])
  end

  def test_a_place_that_no_longer_reads_the_file_is_named
    write('README.md', 'version 1.2.2')
    commit
    assert_equal({ '版を読む場所' => 'VERSIONを読んでいない: README.md' }, behind)
  end

  def test_what_a_person_has_not_done_holds_the_release
    write('release/needs.yml', "\"1.2.3\":\n  - {what: 声を決める, done: false}\n  - {what: 済んだ事, done: true}\n")
    commit
    assert_equal({ '人間が済ませる事' => '声を決める' }, behind)
  end

  def test_an_edit_or_a_commit_that_is_not_on_main_holds_it
    write('HANDOFF.md', 'words')
    assert_match(/commitしていない/, behind['mainと同じcommit'])
    git(@root, 'add', '.')
    git(@root, 'commit', '-qm', 'two')
    assert_match(/mergeされた物から打つ/, behind['mainと同じcommit'])
  end

  def test_a_pin_nobody_can_fetch_or_a_document_out_of_step_holds_it
    @failing = ['check_deps_pushed', 'source_rules_test']
    assert_equal ['pinの公開', '文書、skill、規律、検査票の対応表'], behind.keys
  end

  def test_only_a_pass_of_what_is_released_counts
    write('apps/robot/app.rb', 'changed after the pass')
    commit
    assert_match(/合格の後で.*首/, behind['robotの検査'])
    passed('verdict' => 'incomplete')
    commit
    assert_match(/合格した記録が無い/, behind['robotの検査'])
  end

  def test_a_failure_a_person_accepted_is_shown
    passed('verdict' => 'pass', 'waived' => { 'led' => { 'reason' => '机が狭い' } })
    commit
    shown = ReleaseSync.new(root: @root, version: '1.2.3', run: ->(*_) { ['', Done.new(true)] }).findings.last
    assert_match(/人間が認めた失敗: led（机が狭い）/, shown.detail)
  end

  def test_the_places_read_the_version_in_this_tree
    ReleaseSync::PLACES.each { |path, words| assert_include File.read(File.join(ROOT, path)), words, path }
  end
end
