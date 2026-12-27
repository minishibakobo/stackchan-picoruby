require 'test/unit'
require 'open3'
require 'tmpdir'

class PicorubyBuildTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  BUILD = File.join(ROOT, 'tools/picoruby_build.sh')
  WANTED = File.read(File.join(ROOT, '.ruby-version')).strip

  def build(ruby)
    Dir.mktmpdir do |bin|
      path = File.join(bin, 'ruby')
      File.write(path, "#!/bin/sh\n#{ruby}\n")
      File.chmod(0o755, path)
      env = { 'PICORUBY_BUILD_RUBY' => bin, 'HOME' => bin, 'BUNDLE_GEMFILE' => '/project/Gemfile', 'BUNDLE_LOCKFILE' => '/project/Gemfile.lock', 'RUBYOPT' => '-W0',
              'BUNDLER_ORIG_PATH' => '/another/ruby/bin', 'BUNDLER_ORIG_GEM_HOME' => '/another/ruby/gems' }
      out, err, status = Open3.capture3(env, BUILD, 'env')
      assert status.success?, err
      return out.lines(chomp: true).to_h { |line| line.split('=', 2).then { |k, v| [k, v.to_s] } }, err, bin
    end
  end

  def test_the_wanted_ruby_builds_with_zjit_and_without_this_projects_bundle
    env, err, bin = build("[ \"$1\" = --zjit ] || printf #{WANTED}")
    assert env.fetch('PATH').start_with?("#{bin}:")
    assert_match(/\A--zjit /, env.fetch('RUBYOPT'))
    assert_empty env.keys & %w[BUNDLE_GEMFILE BUNDLE_LOCKFILE]
    assert_empty err
  end

  def test_bundler_leaves_the_lock_file_of_picoruby_alone
    assert_equal 'true', build("printf #{WANTED}")[0].fetch('BUNDLE_FROZEN')
  end

  def test_a_bundler_that_starts_again_stays_on_the_wanted_ruby
    assert_empty build("printf #{WANTED}")[0].keys.grep(/\ABUNDLER_ORIG_/)
  end

  def test_a_ruby_without_zjit_builds_and_says_so
    env, err, = build("[ \"$1\" = --zjit ] && exit 1; printf #{WANTED}")
    assert_false env.key?('RUBYOPT')
    assert_match(/no ZJIT/, err)
  end
end
