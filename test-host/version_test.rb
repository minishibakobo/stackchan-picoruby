require 'test/unit'
require 'fileutils'
require 'tmpdir'
require 'version'

class VersionTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  def test_the_version_is_three_numbers_with_dev_until_a_person_orders_a_release
    assert_match(/\A\d+\.\d+\.\d+(-dev)?\z/, StackchanVersion.read(ROOT))
    Dir.mktmpdir do |root|
      File.write(File.join(root, 'VERSION'), "v1.2\n")
      assert_raise(ArgumentError) { StackchanVersion.read(root) }
    end
  end

  def test_no_other_file_carries_a_version_of_its_own
    plist = File.read(File.join(ROOT, 'pc/stackchan-pico/StackchanPico-Info.plist'))
    assert_not_match(/CFBundleShortVersionString/, plist)
    %w[ios watchos].each do |app|
      assert_equal ['${STACKCHAN_VERSION}'], File.read(File.join(ROOT, 'apps', app, 'project.yml')).scan(/MARKETING_VERSION: (\S+)/).flatten
    end
  end

  def test_the_source_for_the_robot_holds_both_as_strings
    space = Module.new
    space.module_eval(StackchanVersion.source('1.2.3', 'abc1234-dirty'))
    assert_equal %w[1.2.3 abc1234-dirty], [space::StackChan::VERSION, space::StackChan::COMMIT]
  end

  def test_the_commit_is_dirty_only_when_what_the_robot_carries_is
    Dir.mktmpdir do |root|
      git = ->(*args) { assert system('git', '-C', root, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', *args, out: File::NULL) }
      assert_equal 'unknown', StackchanVersion.commit(root, 'app.rb')
      git.('init', '-q')
      File.write(File.join(root, 'app.rb'), 'a')
      git.('add', '.')
      git.('commit', '-qm', 'one')
      sha = StackchanVersion.commit(root, 'app.rb')
      assert_match(/\A\h{7}\z/, sha)
      File.write(File.join(root, 'words.md'), 'w')
      assert_equal sha, StackchanVersion.commit(root, 'app.rb')
      File.write(File.join(root, 'app.rb'), 'b')
      assert_equal "#{sha}-dirty", StackchanVersion.commit(root, 'app.rb')
    end
  end
end
