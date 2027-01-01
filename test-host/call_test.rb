require 'test/unit'
require 'open3'
require 'tmpdir'
require 'fileutils'

class CallTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  NEVER = 1_000_000

  class << self
    attr_reader :dir, :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'call')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-O2', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/call_line.c'), File.join(ROOT, 'mrbgems/picoruby-stackchan-home/src/stackchan_call.c'))
      raise out unless status.success?
    end

    def shutdown = FileUtils.rm_rf(@dir)
  end

  def call(live: 1000, reply: NEVER, reply_until: NEVER, peak: 3000, flush: NEVER, ended: 9000, hang_up: NEVER)
    out, status = Open3.capture2e(self.class.bin, *[live, reply, reply_until, peak, flush, ended, hang_up].map(&:to_s))
    assert status.success?, "exit #{status.exitstatus}"
    out.lines.map(&:split).each_with_object(Hash.new { |h, k| h[k] = [] }) { |(what, at), seen| seen[what.to_sym] << Integer(at) }
  end

  def test_muse_hears_nothing_before_it_answers
    seen = call
    assert_includes 1000..1064, seen[:send].first
    assert_includes 8900..9000, seen[:send].last
  end

  def test_muse_does_not_hear_itself
    seen = call(reply: 2000, reply_until: 4000)
    deaf = seen[:send].each_cons(2).max_by { |a, b| b - a }
    assert_includes 1960..2000, deaf[0]
    assert_includes 4500..4620, deaf[1]
  end

  def test_silence_from_muse_does_not_close_the_microphone
    seen = call(reply: 2000, reply_until: 4000, peak: 100)
    assert_operator seen[:send].each_cons(2).map { |a, b| b - a }.max, :<, 70
  end

  def test_what_muse_takes_back_is_cut_off
    seen = call(reply: 2000, reply_until: 8000, flush: 3000)
    assert_equal 1, seen[:cut].size
    assert_operator seen[:play].last, :<=, 3000
  end

  def test_a_hang_up_cuts_muse_off_and_waits_for_the_end
    seen = call(reply: 2000, reply_until: 8000, hang_up: 3000)
    assert_operator seen[:play].last, :<=, 3000
    assert_operator seen[:send].last, :<=, 2000
    assert_equal seen[:cut], seen[:end]
    assert_includes 100..120, seen[:over].first - seen[:end].first
  end

  def test_a_call_that_never_ends_is_given_up
    seen = call(ended: NEVER, hang_up: 3000)
    assert_in_delta 20_000, seen[:over].first - seen[:end].first, 20
  end

  def test_what_muse_said_last_is_played_to_its_end
    seen = call(reply: 2000, reply_until: 4000, ended: 3000)
    assert_includes 3960..4000, seen[:play].last
    assert_equal [], seen[:end]
    assert_equal [], seen[:cut]
  end
end
