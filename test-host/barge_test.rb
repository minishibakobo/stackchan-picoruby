require 'test/unit'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/barge'

class BargeTest < Test::Unit::TestCase
  CHUNK_MS = 32

  def feed(rows)
    barge = StackchanBarge.new
    rows.map do |cleaned, reference, sounding, alike|
      barge.feed(barge.hear(cleaned, reference), alike || 0, sounding == 1)
    end
  end

  NOTHING, DUCK, RELEASE, CUT = 0, 1, 2, 3

  def quiet(chunks) = [[30, 0, 0]] * chunks
  def robot(chunks) = Array.new(chunks) { |i| [2000 / 15 + i % 7 * 9, i % 5 == 4 ? 300 : 2000, 1] }
  def person_over_robot(chunks) = Array.new(chunks) { |i| [i % 6 == 5 ? 90 : 1200, 2000, 1] }

  def test_the_robot_alone_never_stops_itself
    assert_equal [NOTHING], feed(quiet(60) + robot(20_000)).uniq
  end

  def test_the_robots_own_sound_the_canceller_leaves_whole_never_stops_it
    [500, 2000, 9000].each do |left|
      assert_equal [NOTHING], feed(quiet(60) + [[left, 1000, 1, 95]] * 200).uniq
    end
  end

  def test_what_the_canceller_leaves_is_learnt_when_it_no_longer_looks_like_the_sound
    assert_equal [NOTHING], feed(quiet(60) + [[700, 1000, 1, 5]] * 200).uniq
    louder = feed(quiet(60) + [[700, 1000, 1, 5]] * 100 + [[3000, 1000, 1, 5]] * 20)
    assert_include louder, CUT
  end

  def test_a_person_is_still_heard_after_a_long_sound_that_was_not_cancelled
    actions = feed(quiet(60) + [[500, 1000, 1, 95]] * 300 + [[2500, 1000, 1, 10]] * 20)
    assert_equal [DUCK, CUT], (actions - [NOTHING]).first(2)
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

  def test_the_noise_of_the_room_is_no_speech_however_loud_it_is_when_the_microphone_opens
    [60, 110, 220, 1000].each do |room|
      barge = StackchanBarge.new
      heard = Array.new(400) do |i|
        barge.feed(barge.hear(i < 4 ? 0 : room + i * 7 % (room / 5), 0), 0, false)
        barge.speech
      end
      assert_equal [false], heard.uniq, "room of #{room}"
    end
  end

  def test_speech_is_heard_from_its_start_once_the_room_is_known
    barge = StackchanBarge.new
    heard = ([150] * 30 + [1500] * 20).map do |cleaned|
      barge.feed(barge.hear(cleaned, 0), 0, false)
      barge.speech
    end
    assert_equal [false] * 30 + [true] * 20, heard
  end

  def test_speech_while_the_robot_is_silent_cuts_nothing
    assert_equal [NOTHING], feed(quiet(60) + [[1200, 0, 0]] * 40).uniq
  end

  def test_a_room_that_gets_louder_becomes_the_new_silence
    actions = feed(quiet(60) + [[300, 0, 0]] * 300 + [[330, 0, 1]] * 100)
    assert_equal [NOTHING], actions.uniq
  end
end
