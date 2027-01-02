require 'test/unit'
require 'yaml'

class R2p2RefTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  def default_of(name) = File.read(File.join(ROOT, 'Rakefile'))[/^#{name}\s*=\s*ENV\["[^"]+"\]\s*\|\|\s*"([^"]+)"/, 1]

  def test_the_rakefile_clones_the_commits_the_check_lock_pins
    lock = YAML.load_file(File.join(ROOT, 'check', 'lock.yml'))
    assert_equal lock.dig('firmware', 'R2P2-ESP32'), default_of('R2P2_ESP32_REF')
    assert_equal lock.dig('darwin', 'picoruby'), default_of('DARWIN_PICORUBY_REF')
  end

  def test_robot_and_apps_run_upstreams_picoruby_at_one_commit
    lock = YAML.load_file(File.join(ROOT, 'check', 'lock.yml'))
    assert_equal lock.dig('firmware', 'picoruby'), lock.dig('darwin', 'picoruby')
    assert_equal %w[https://github.com/picoruby/R2P2-ESP32.git https://github.com/picoruby/picoruby.git],
                 [default_of('R2P2_ESP32_REPO'), default_of('DARWIN_PICORUBY_REPO')]
  end

  def test_bin_picorake_reads_the_ref_from_the_rakefile_instead_of_holding_its_own
    launcher = File.read(File.join(ROOT, 'bin', 'picorake'))
    refute_match(/claude\//, launcher)
    script = launcher[/^default_of\(\) \{\n.*?\n\}\n/m]
    assert_not_nil script, 'default_of not found in bin/picorake'
    ref = IO.popen(['sh', '-c', "root=$1\n#{script}default_of R2P2_ESP32_REF", 'sh', ROOT], &:read).strip
    assert_equal File.read(File.join(ROOT, 'Rakefile'))[/^R2P2_ESP32_REF\s*=.*\|\|\s*"([^"]+)"/, 1], ref
  end
end
