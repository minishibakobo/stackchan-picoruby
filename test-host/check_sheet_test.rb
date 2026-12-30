require 'test/unit'
require 'fileutils'
require 'tmpdir'
require_relative '../check/sheet'

class CheckSheetTest < Test::Unit::TestCase
  REPO = File.expand_path('..', __dir__)
  DEFINITION = DeviceCheck.definition
  AUTO = DEFINITION['auto']
  HUMAN = DEFINITION['human']
  FEATURES = DEFINITION['features']
  ROBOT = 'mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot'
  MAC = 'mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller'

  def sheet(*paths) = DeviceCheck::Sheet.new(DEFINITION, paths)

  def noises = AUTO.select { |_, item| item['noise'] }.keys

  def test_every_file_and_pin_of_this_repository_has_a_place_in_the_table
    files = IO.popen(['git', '-c', "safe.directory=#{REPO}", '-C', REPO, 'ls-files', '--cached', '--others', '--exclude-standard'], &:read).lines(chomp: true)
    pins = DeviceCheck::Changes.pins(YAML.safe_load_file(File.join(REPO, 'check/lock.yml'))).keys
    assert_not_empty files
    assert_equal [], sheet(*files - DeviceCheck::LOCK_PLACES, *pins).unlisted
  end

  def test_the_table_names_only_items_and_features_that_exist
    assert_equal [], FEATURES.values.flat_map { |f| f['auto'] } - AUTO.keys
    assert_equal [], FEATURES.values.flat_map { |f| f['human'] } - HUMAN.keys
    assert_equal [], FEATURES.values.flat_map { |f| f['near'] } - FEATURES.keys
    assert_equal [], DEFINITION['shared'].flat_map { |s| s['features'] } - FEATURES.keys
    assert_equal [], AUTO.values.flat_map { |item| item['needs'].to_a } - AUTO.keys
    assert_equal [], DEFINITION['rules']['fixed_auto'] - AUTO.keys
    assert_equal [], DEFINITION['rules']['fixed_human'] - HUMAN.keys
  end

  def test_every_item_belongs_to_a_feature_and_runs_after_what_it_needs
    assert_equal [], AUTO.keys - FEATURES.values.flat_map { |f| f['auto'] } - DEFINITION['rules']['fixed_auto']
    assert_equal [], HUMAN.keys - FEATURES.values.flat_map { |f| f['human'] }
    AUTO.each { |name, item| item['needs'].to_a.each { |need| assert_operator AUTO.keys.index(need), :<, AUTO.keys.index(name), name } }
    order = %w[start quiet sound iphone]
    assert_equal order, AUTO.values.map { |item| item['group'] }.chunk_while { |a, b| a == b }.map(&:first)
  end

  def test_every_item_for_a_person_says_what_to_do_what_is_good_and_what_sounds
    HUMAN.each { |name, item| assert_equal %w[do good sound], item.keys - ['prepare'], name }
    assert_equal [], HUMAN.values.flat_map(&:values).grep(/\d+ ?(秒|s)以内/)
  end

  def test_a_changed_feature_brings_its_items_its_neighbours_machine_items_and_the_fixed_ones
    s = sheet("#{ROBOT}/head.rb")
    assert_equal %w[servo], s.changed
    assert_equal %w[link], s.near
    assert_equal FEATURES['servo']['auto'], AUTO.keys & s.auto('changed')
    assert_equal ['pc:up', 'face', 'timings', 'release and reconnect'], s.auto('near')
    assert_equal %w[servo voice talk], s.human
    assert_equal %w[voice talk], s.human('fixed')
    assert_equal ['flash identity', 'boot', 'tell', 'versions', 'stack high-water'].sort, s.auto('fixed').sort
  end

  def test_a_shared_file_brings_each_feature_that_works_through_it
    assert_include sheet("#{MAC}/daemon.rb").human, 'corners'
    assert_not_include sheet("#{MAC}/daemon.rb").human, 'led'
    assert_include sheet('apps/ios/app.rb').human, 'iphone_face'
  end

  def test_noise_is_played_only_after_a_change_of_the_microphone_or_the_sound
    assert_equal [], sheet("#{ROBOT}/head.rb", "#{MAC}/mind.rb").auto & noises
    assert_equal noises, sheet("#{ROBOT}/ear.rb").auto & noises
    assert_equal noises, sheet("#{ROBOT}/voice.rb").auto & noises
    assert_match(/\| microphone \| マイクも音も変えていない/, sheet("#{ROBOT}/head.rb").markdown)
  end

  def test_an_item_brings_what_it_needs
    s = sheet('mrbgems/picoruby-stackchan-camera/src/stackchan_camera.c')
    s.auto.each { |name| assert_equal [], AUTO[name]['needs'].to_a - s.auto, name }
  end

  def test_a_file_the_table_lacks_brings_every_feature
    s = sheet('new/thing.c')
    assert_equal FEATURES.keys, s.changed
    assert_equal AUTO.keys, s.auto
    assert_equal HUMAN.keys.sort, s.human.sort
    assert_match(/対応表に無いfile.*`new\/thing\.c`/, s.markdown)
    assert_equal [], s.left_out
  end

  def test_a_change_that_reaches_no_robot_needs_the_desk_only
    s = sheet('README.md', 'mrbgems/picoruby-si12t/test/si12t_test.rb')
    assert_false s.robot?
    assert_equal [[], [], ['bin/picorake test']], [s.auto, s.human, s.desk]
    assert_match(/実機の自動検査と受け入れ検査は要らない/, s.markdown)
  end

  def test_what_is_not_looked_at_is_all_the_rest_each_with_a_reason
    s = sheet("#{ROBOT}/face.rb")
    left = s.left_out
    assert_equal AUTO.size + HUMAN.size, s.auto.size + s.human.size + left.size
    assert_equal [], left.select { |_, why| why.empty? }
    assert_equal '「曲を鳴らす」は関連だけなので、自動検査だけで見る', sheet("#{ROBOT}/voice.rb").left_out.to_h['人: music']
  end

  def test_a_page_for_a_person_holds_six_items_at_most_and_the_fixed_ones_come_first
    s = sheet('new/thing.c')
    assert_equal DEFINITION['rules']['fixed_human'], s.human.first(3)
    assert_equal s.human, s.pages.flatten
    assert_operator s.pages.map(&:size).max, :<=, 6
    assert_match(/1枚目（全部で#{s.pages.size}枚）/, s.markdown)
    assert_match(/始める前に流す命令: `bin\/picorake watchos:device:all`/, s.markdown)
  end

  def test_the_firmware_s_files_ask_for_the_qemu_gate_and_the_apps_for_the_simulator
    assert_equal ['bin/picorake test', 'bin/picorake r2p2:qemu_check'], sheet("#{ROBOT}/head.rb").desk
    assert_equal ['bin/picorake test', 'Skill stackchan-apple-simulator（Macが要る）'], sheet('apps/ios/app.rb').desk
  end

  def repository
    root = Dir.mktmpdir
    git = ->(*args) { assert system('git', '-C', root, '-c', 'user.name=t', '-c', 'user.email=t@example.invalid', *args, out: File::NULL) }
    git.('init', '-q')
    yield root, git, lambda { |path, text|
      FileUtils.mkdir_p(File.dirname(File.join(root, path)))
      File.write(File.join(root, path), text)
    }
  ensure
    FileUtils.rm_rf(root)
  end

  def lock(scservo, note = '') = "#{note}firmware:\n  repos:\n    picoruby-scservo: #{scservo}\n    picoruby-ili9342: aa\n"

  def test_the_lock_is_compared_pin_by_pin_across_its_old_place_and_a_comment_is_no_change
    repository do |root, git, write|
      write.('acceptance/lock.yml', lock('11'))
      git.('add', '.')
      git.('commit', '-qm', 'one')
      File.rename(File.join(root, 'acceptance'), File.join(root, 'check'))
      write.('check/lock.yml', lock('11', "# words\n"))
      assert_equal [], DeviceCheck::Changes.new(root, 'HEAD').paths
      write.('check/lock.yml', lock('22'))
      assert_equal ['lock/firmware/repos/picoruby-scservo'], DeviceCheck::Changes.new(root, 'HEAD').paths
    end
    assert_equal %w[servo], sheet('lock/firmware/repos/picoruby-scservo').changed
  end

  def test_changes_are_the_commits_the_edits_and_the_new_files_since_the_base
    repository do |root, git, write|
      write.('check/lock.yml', lock('11'))
      write.('moved.rb', "words\n" * 20)
      write.('gone.rb', 'gone')
      git.('add', '.')
      git.('commit', '-qm', 'one')
      git.('mv', 'moved.rb', 'here.rb')
      git.('rm', '-q', 'gone.rb')
      git.('commit', '-qm', 'two')
      write.('new.rb', 'new')
      assert_equal %w[gone.rb here.rb new.rb], DeviceCheck::Changes.new(root, 'HEAD~1').paths
      assert_equal %w[gone.rb here.rb], DeviceCheck::Changes.new(root, 'HEAD~1', 'HEAD').paths
      assert_raise(ArgumentError) { DeviceCheck::Changes.new(root, 'nowhere') }
    end
  end
end
