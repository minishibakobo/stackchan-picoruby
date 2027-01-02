require 'test/unit'
require 'open3'

class AppleAppEnvTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  RAKEFILE = File.join(ROOT, 'Rakefile')

  def argv_of(platform, task)
    source = File.read(RAKEFILE)[/^APPLE_APPS = .*?^def apple_app_rake.*?^end\n/m]
    rakefile = Module.new
    { APPLE_VERSION: '1.2.3', R2P2_DARWIN_ROOT: ROOT, FOUNDATION_MODEL_GEMDIR: ROOT, VISION_GEMDIR: ROOT,
      PICORUBY_BUILD: File.join(ROOT, 'tools/picoruby_build.sh') }.each { |name, value| rakefile.const_set(name, value) }
    rakefile.module_eval(source, RAKEFILE)
    asked = []
    rake = Object.new.extend(rakefile)
    rake.define_singleton_method(:darwin_picoruby) { asked << :picoruby_at_the_lock }
    rake.define_singleton_method(:run) { |*argv| asked << argv }
    rake.apple_app_rake(platform, task)
    assert_equal :picoruby_at_the_lock, asked.shift
    asked.shift
  end

  def test_xcode_gets_no_compiler_of_the_picoruby_build
    argv = argv_of('ios', 'device:build')
    out, status = Open3.capture2({ 'CC' => 'ccache gcc', 'CXX' => 'ccache g++' }, *argv.take(argv.index('rake')))
    assert status.success?
    names = out.lines.map { |line| line[/\A\w+(?==)/] }
    assert_include names, 'APP_SCHEME'
    assert_include out.lines(chomp: true), 'STACKCHAN_VERSION=1.2.3'
    assert_empty names & %w[CC CXX]
  end
end
