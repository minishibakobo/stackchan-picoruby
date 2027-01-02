require 'test/unit'
require 'fileutils'
require 'tmpdir'
require_relative '../lib/idf_components'

class IdfComponentsTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  def setup
    @dir = Dir.mktmpdir
    @upstream = File.join(@dir, 'vendor/components/picoruby-esp32')
    @picoruby = File.join(@dir, 'vendor/picoruby')
    FileUtils.mkdir_p(%w[mrb mrblib build_config picoruby].map { |name| File.join(@upstream, name) })
    %w[CMakeLists.txt picoruby-esp32.c mrb/main_task.c build_config/xtensa-esp-picoruby.rb].each { |name| File.write(File.join(@upstream, name), 'upstream') }
    @config = File.join(@dir, 'mine.rb')
    File.write(@config, 'mine')
    @vm = File.join(@dir, 'build/idf/picoruby-esp32')
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def vm = IdfComponents.vm(@vm, @upstream, @picoruby, @config)

  def test_everything_but_the_build_config_is_upstreams_own_file
    assert_equal @vm, vm
    %w[CMakeLists.txt picoruby-esp32.c mrblib].each { |name| assert_equal File.join(@upstream, name), File.readlink(File.join(@vm, name)) }
    assert_equal 'mine', File.read(File.join(@vm, 'build_config/xtensa-esp-picoruby.rb'))
    assert_equal 'upstream', File.read(File.join(@upstream, 'build_config/xtensa-esp-picoruby.rb'))
  end

  def test_picoruby_is_the_one_of_this_repo_not_upstreams_submodule
    assert_equal @picoruby, File.readlink(File.join(vm, 'picoruby'))
  end

  def test_a_picoruby_that_moved_takes_the_place_of_the_old_link_and_leaves_the_old_tree
    vm
    old = @picoruby
    FileUtils.mkdir_p(old)
    @picoruby = File.join(@dir, 'elsewhere')
    assert_equal @picoruby, File.readlink(File.join(vm, 'picoruby'))
    assert_empty Dir.children(old)
  end

  def test_what_the_build_writes_stays_out_of_upstreams_tree
    vm
    FileUtils.mkdir_p(File.join(@vm, 'mrb'))
    File.write(File.join(@vm, 'mrb/main_task.c'), 'built')
    vm
    assert_equal 'built', File.read(File.join(@vm, 'mrb/main_task.c'))
    assert_equal 'upstream', File.read(File.join(@upstream, 'mrb/main_task.c'))
  end

  def test_a_file_upstream_drops_or_adds_is_followed
    vm
    File.delete(File.join(@upstream, 'picoruby-esp32.c'))
    File.write(File.join(@upstream, 'vm.c'), 'upstream')
    vm
    assert_false File.symlink?(File.join(@vm, 'picoruby-esp32.c'))
    assert_equal 'upstream', File.read(File.join(@vm, 'vm.c'))
  end

  def test_a_link_that_is_right_is_left_alone
    vm
    before = File.lstat(File.join(@vm, 'CMakeLists.txt')).ino
    vm
    assert_equal before, File.lstat(File.join(@vm, 'CMakeLists.txt')).ino
  end

  def test_the_board_s_components_go_beside_the_vm
    FileUtils.mkdir_p(File.join(@dir, 'r2p2/components/picoruby-esp32'))
    dirs = IdfComponents.list(@dir, File.join(@dir, 'r2p2'), @picoruby, @config).map { |dir| dir.delete_prefix("#{@dir}/") }
    assert_equal %w[r2p2/main mrbgems/picoruby-stackchan-board/idf mrbgems/picoruby-stackchan-camera/idf mrbgems/picoruby-stackchan-sound/idf build/idf/picoruby-esp32], dirs
    dirs[1..3].each { |dir| assert File.directory?(File.join(ROOT, dir)), dir }
  end
end
