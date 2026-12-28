require 'test/unit'
require 'fileutils'
require 'tmpdir'
require 'job_pool'
require 'test_inputs'

class TestInputsTest < Test::Unit::TestCase
  REPO = File.expand_path('..', __dir__)
  JOBS = { 'one' => %w[a.rb shared/*.rb], 'two' => %w[b.rb shared/*.rb] }

  def setup
    @root = Dir.mktmpdir
    { 'a.rb' => 'a', 'b.rb' => 'b', 'shared/s.rb' => 's', 'README.md' => 'words', 'Rakefile' => 'tasks', '.gitignore' => "build/\n" }.each { |path, text| write(path, text) }
    assert system('git', 'init', '-q', @root)
  end

  def teardown = FileUtils.rm_rf(@root)

  def write(path, text)
    FileUtils.mkdir_p(File.dirname(File.join(@root, path)))
    File.write(File.join(@root, path), text)
  end

  def inputs(outside: 'trees', jobs: JOBS)
    TestInputs.new(root: @root, jobs: jobs.map { |name, reads| JobPool::Job.new(name, nil, reads) }, outside: outside)
  end

  def runs(**given) = inputs(**given).choose.runs

  def pass_all = inputs.record(JOBS.keys)

  def test_every_check_runs_until_it_has_passed_here
    assert_equal %w[one two], runs
    inputs.record(%w[one])
    assert_equal %w[two], runs
    inputs.record(%w[two])
    assert_equal [], runs
  end

  def test_a_changed_file_runs_the_checks_that_read_it
    pass_all
    write('a.rb', 'changed')
    assert_equal({ 'a.rb' => 1 }, inputs.choose.changed)
    assert_equal %w[one], runs
    write('shared/s.rb', 'changed')
    assert_equal %w[one two], runs
  end

  def test_a_file_put_back_as_it_passed_runs_nothing
    pass_all
    write('a.rb', 'changed')
    write('a.rb', 'a')
    assert_equal [], runs
  end

  def test_added_deleted_and_no_longer_executable_files_are_changes
    write('shared/run.rb', 'run')
    File.chmod(0o755, File.join(@root, 'shared/run.rb'))
    assert_equal %w[one two], runs
    pass_all
    File.chmod(0o644, File.join(@root, 'shared/run.rb'))
    assert_equal %w[one two], runs
    pass_all
    File.delete(File.join(@root, 'a.rb'))
    assert_equal %w[one], runs
  end

  def test_a_file_no_check_is_known_to_read_runs_every_check
    pass_all
    write('new/thing.txt', 'new')
    assert_equal %w[one two], runs
    assert_equal %w[new/thing.txt], inputs.choose.unknown
    pass_all
    write('.gitignore', "build/\nother/\n")
    assert_equal %w[one two], runs
  end

  def test_what_runs_the_checks_and_what_git_does_not_see_run_every_check
    pass_all
    write('Rakefile', 'changed')
    assert_equal %w[one two], runs
    pass_all
    assert_equal %w[one two], runs(outside: 'newer trees')
  end

  def test_a_document_runs_only_the_check_of_the_whole_tree
    jobs = JOBS.merge('host source_rules_test.rb' => nil)
    inputs(jobs: jobs).record(jobs.keys)
    write('README.md', 'other words')
    assert_equal ['host source_rules_test.rb'], runs(jobs: jobs)
  end

  def test_a_check_that_says_nothing_of_what_it_reads_runs_after_any_change
    jobs = JOBS.merge('quiet' => nil)
    inputs(jobs: jobs).record(jobs.keys)
    write('a.rb', 'changed')
    assert_equal %w[one quiet], runs(jobs: jobs)
  end

  def test_a_trace_names_the_files_and_directories_a_check_did_not_say
    trace = <<~TRACE
      1 openat(AT_FDCWD</>, "#{@root}/b.rb", O_RDONLY) = 3</b.rb>
      1 newfstatat(AT_FDCWD</>, "#{TestInputs::STARTS}", 0x1, 0) = -1 ENOENT (No such file or directory)
      1 openat(AT_FDCWD<#{@root}>, "a.rb", O_RDONLY) = 3</a.rb>
      1 openat(AT_FDCWD<#{@root}/shared>, "../b.rb", O_RDONLY) = 3</b.rb>
      1 openat(AT_FDCWD<#{@root}>, "shared", O_RDONLY|O_DIRECTORY) = 3</shared>
      1 openat(AT_FDCWD<#{@root}>, "Rakefile", O_RDONLY) = 3</Rakefile>
    TRACE
    assert_equal %w[b.rb], inputs.undeclared('one', trace)
    assert_equal %w[b.rb shared/], inputs(jobs: { 'one' => %w[a.rb shared/s.rb], 'two' => %w[b.rb] }).undeclared('one', trace)
  end

  def test_every_host_test_says_what_it_reads_and_no_name_is_left_over
    named = [*TestInputs::BROAD.keys, *TestInputs::READS.keys].grep(/\Ahost /).map { |name| name.split.last }
    assert_equal Dir.children(File.join(REPO, 'test-host')).grep(/_test\.rb\z/).sort, named.sort
  end
end
