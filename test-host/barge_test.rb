require 'test/unit'
require 'open3'
require 'tmpdir'

class BargeTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan-sound')
  CHUNK_MS = 32

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'barge')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/barge_line.c'), File.join(GEM, 'src/stackchan_barge.c'))
      raise out unless status.success?
    end

    def shutdown = FileUtils.rm_rf(@dir)
  end

  def feed(rows)
    out, status = Open3.capture2(self.class.bin, stdin_data: rows.map { |r| "#{r.join(' ')}\n" }.join)
    assert status.success?
    out.split.map(&:to_i)
  end

  NOTHING, DUCK, RELEASE, CUT = 0, 1, 2, 3

  def quiet(chunks) = [[30, 0, 0]] * chunks
  def robot(chunks) = Array.new(chunks) { |i| [2000 / 15 + i % 7 * 9, i % 5 == 4 ? 300 : 2000, 1] }
  def person_over_robot(chunks) = Array.new(chunks) { |i| [i % 6 == 5 ? 90 : 1200, 2000, 1] }

  def test_the_robot_alone_never_stops_itself
    assert_equal [NOTHING], feed(quiet(60) + robot(20_000)).uniq
  end

  def test_a_person_ducks_the_robot_first_and_stops_it_within_half_a_second
    actions = feed(quiet(60) + robot(100) + person_over_robot(20))
    assert_equal 160 + 3, actions.index(DUCK)
    assert_include 300..500, (actions.index(CUT) - 160 + 1) * CHUNK_MS
  end

  def test_a_short_noise_ducks_at_most_and_the_loudness_comes_back
    actions = feed(quiet(60) + robot(100) + person_over_robot(5) + robot(30))
    assert_not_include actions, CUT
    assert_equal [DUCK, RELEASE], actions - [NOTHING]
  end

  def test_a_knock_of_two_chunks_changes_nothing
    assert_equal [NOTHING], feed(quiet(60) + robot(100) + person_over_robot(2) + robot(30)).uniq
  end

  def test_the_end_of_the_sound_brings_the_loudness_back
    actions = feed(quiet(60) + robot(100) + person_over_robot(5) + quiet(3))
    assert_equal [DUCK, RELEASE], actions - [NOTHING]
  end

  def test_speech_while_the_robot_is_silent_cuts_nothing
    assert_equal [NOTHING], feed(quiet(60) + [[1200, 0, 0]] * 40).uniq
  end

  def test_a_room_that_gets_louder_becomes_the_new_silence
    actions = feed(quiet(60) + [[300, 0, 0]] * 300 + [[330, 0, 1]] * 100)
    assert_equal [NOTHING], actions.uniq
  end
end
