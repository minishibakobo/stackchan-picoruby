require 'test/unit'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/barge'

class KernelBargeTest < Test::Unit::TestCase
  NOTHING, DUCK, RELEASE, CUT = 0, 1, 2, 3

  def barge(**state)
    StackchanBarge.new.tap { |made| { settling: 0, **state }.each { |name, value| made.instance_variable_set("@#{name}", value) } }
  end

  def get(barge, name) = barge.instance_variable_get("@#{name}")

  def test_it_begins_strict
    made = StackchanBarge.new
    assert_equal [400, 200, 100, 20, false], [made.over_noise, made.over_echo, made.leak, made.noise, made.speech]
    assert_equal 4000, get(made, :leaking)
    spoken = Array.new(13) { made.feed(true, 0, true); made.speech }
    assert_equal [false] * 12 + [true], spoken
  end

  def test_loud_is_four_times_the_noise
    assert_equal [false, true], [80, 81].map { |cleaned| barge.hear(cleaned, 0) }
    assert_equal [false, true], [300, 301].map { |cleaned| barge(noise: 100, over_noise: 300).hear(cleaned, 0) }
  end

  def test_the_echo_fades_by_a_quarter
    assert_equal [75, 75, 76, 7], [[100, 10], [100, 75], [100, 76], [10, 0]].map { |echo, reference| barge(echo: echo).tap { |made| made.hear(0, reference) }.then { |made| get(made, :echo) } }
  end

  def test_loud_over_the_echo_is_twice_what_is_left_of_it
    assert_equal [false, true], [1000, 1001].map { |cleaned| barge(leaking: 500).hear(cleaned, 1000) }
    assert_equal [false, true], [200, 201].map { |cleaned| barge(leaking: 50).hear(cleaned, 1000) }
    assert_equal [false, true], [1500, 1501].map { |cleaned| barge(leaking: 500, over_echo: 300).hear(cleaned, 1000) }
    assert_equal [false, true], [65_536, 65_537].map { |cleaned| barge(leaking: 20_000).hear(cleaned, 32_000) }
  end

  def test_speech_is_loud_and_not_like_the_sound
    said = [[true, 39], [true, 40], [false, 0]].map { |louder, alike| barge.tap { |made| made.feed(louder, alike, false) }.speech }
    assert_equal [true, false, false], said
  end

  def noise_after(cleaned, sounding: false, loud: false, **state)
    made = barge(cleaned: cleaned, loud: loud, **state)
    made.feed(false, 0, sounding)
    made.noise
  end

  def test_while_it_settles_the_noise_goes_half_way
    assert_equal [60, 20, 35, 20], [[100, 20], [0, 20], [0, 70], [0, 41]].map { |cleaned, noise| noise_after(cleaned, noise: noise, settling: 3) }
    assert_equal 20, noise_after(100, settling: 3, sounding: true)
  end

  def test_the_noise_falls_fast_and_rises_slowly
    falls_and_rises = [[50, 100], [52, 100], [100, 100], [500, 128], [0, 21], [99, 100], [19, 20]].map { |cleaned, noise| noise_after(cleaned, noise: noise) }
    assert_equal [87, 88, 102, 131, 20, 99, 20], falls_and_rises
    assert_equal [100, 102, 102], [[true, true], [true, false], [false, true]].map { |loud, sounding| noise_after(200, noise: 100, loud: loud, sounding: sounding) }
  end

  def leak_after(cleaned, louder: false, sounding: true, echo: 100, leaking: 1000, noise: 50)
    made = barge(cleaned: cleaned, echo: echo, leaking: leaking, noise: noise)
    made.feed(louder, 0, sounding)
    get(made, :leaking)
  end

  def test_what_the_canceller_leaves_is_learnt_down_by_an_eighth
    assert_equal [3625, 990, 875], [leak_after(100, leaking: 4000), leak_after(99, leaking: 991), leak_after(0)]
    assert_equal [1000, 1000, 878], [leak_after(0, sounding: false), leak_after(0, echo: 40), leak_after(1, echo: 41)]
  end

  def test_what_the_canceller_leaves_is_learnt_up
    assert_equal [1003, 1000, 3251], [leak_after(101), leak_after(100), leak_after(1000)]
    assert_equal [8001, 20_001], [leak_after(30_000, leaking: 4001), leak_after(30_000, leaking: 20_000)]
    assert_equal [4063, 1016], [leak_after(400, leaking: 4000, louder: true), leak_after(200, louder: true)]
  end

  def actions(votes)
    made = barge
    votes.chars.map { |vote| made.feed(vote == '1', 0, vote != '.') }
  end

  def when_is(wanted, votes) = actions(votes).each_index.select { |i| actions(votes)[i] == wanted }

  def test_four_of_the_last_five_lower_the_sound
    assert_equal [[3], [4], [], [4]], ['1111', '11011', '110011', '01111'].map { |votes| when_is(DUCK, votes) }
  end

  def test_five_without_speech_bring_it_back_once
    assert_equal [[8], [], [9]], ['1111000000', '11110000', '1111100000'].map { |votes| when_is(RELEASE, votes) }
    assert_equal [], when_is(RELEASE, '0000000')
  end

  def test_ten_of_the_last_fourteen_end_it
    assert_equal [[9], [13], [], [12]], ['1111111111', '11111111100001', '111111111000001', '1110111011101'].map { |votes| when_is(CUT, votes) }
    assert_equal [0, 0, 0, 1], actions('11111111111111').last(4)
  end

  def test_only_the_last_fourteen_votes_are_kept
    made = barge
    41.times { |i| made.feed(i.even?, 0, true) }
    assert_equal 0b01010101010101, get(made, :votes)
  end

  def test_the_end_of_the_sound_forgets_the_votes
    assert_equal [0, 0, 0, 1, 2, 0], actions('1111..')
    assert_equal [0] * 7, actions('111.111')
  end

  def test_a_reset_forgets_all_but_the_settings
    used = StackchanBarge.new
    used.over_noise = 500
    used.feed(used.hear(3000, 0), 0, false)
    40.times { used.feed(used.hear(30_000, 50), 0, true) }
    fresh = StackchanBarge.new
    %i[leaking settling noise votes ducked speech].each { |name| assert_not_equal get(fresh, name), get(used, name), name.to_s }
    used.reset
    %i[leaking settling noise echo votes ducked speech].each { |name| assert_equal get(fresh, name), get(used, name), name.to_s }
    assert_equal 500, used.over_noise
  end
end
