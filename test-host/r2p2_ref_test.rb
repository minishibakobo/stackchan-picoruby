require 'test/unit'
require 'yaml'

class R2p2RefTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  LOCK = File.join(ROOT, 'check/lock.yml')
  NAMED = %w[Rakefile bin/picorake lib/build_paths.rb tools/device.rb tools/pinned_tree.sh tools/picoruby_latest.sh tools/hooks/cloud_prepare.sh .github/workflows/deps.yml]

  def test_one_line_of_the_lock_names_the_picoruby_of_all
    lock = YAML.load_file(LOCK)
    assert_match(/\A\h{40}\z/, lock['picoruby'])
    assert_equal 1, File.readlines(LOCK).grep(/^ *picoruby:/).size
    assert_equal 1, File.readlines(LOCK).grep(/^ *R2P2-ESP32:/).size
  end

  def test_nothing_else_names_a_commit_of_it
    lock = YAML.load_file(LOCK)
    shas = [lock['picoruby'], lock.dig('firmware', 'R2P2-ESP32')]
    NAMED.each { |file| shas.each { |sha| assert_not_include File.read(File.join(ROOT, file)), sha[0, 7], file } }
  end
end
