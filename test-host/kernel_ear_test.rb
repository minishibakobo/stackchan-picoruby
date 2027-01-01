require 'test/unit'
require_relative 'desk'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/adpcm'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/barge'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/ear'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm'

class KernelEarTest < Test::Unit::TestCase
  Coder = StackChan::Controller::Adpcm
  SILENCE = [0].freeze * 512

  def setup
    StackchanDesk.clear(2048)
    @ear = StackchanEarLogic.new
    @random = Random.new(6)
  end

  def noise(count, peak = 4000) = Array.new(count) { @random.rand(-peak..peak) }
  def loudness(samples) = Math.sqrt(samples.sum { |s| s * s } / samples.size.to_f).to_i
  def desk(*samples) = StackchanDesk.bytes = samples.flatten.pack('s<*')
  def on_the_desk(from, count) = StackchanDesk.bytes.byteslice(from * 2, count * 2).unpack('s<*')

  def started(**settings)
    @ear.start
    settings.each { |name, value| assert_true @ear.set(name.to_s, value) }
    @ear.turn(0)
  end

  def before(mic, reference)
    desk(mic, reference)
    @ear.before
    on_the_desk(512, 512)
  end

  def listen(cleaned, block, sounding: false)
    desk(cleaned, block)
    @ear.listen(sounding)
  end

  def block(samples, sounding: false)
    listen(samples + samples, samples, sounding: sounding)
    @ear.after(sounding)
  end

  def read(room = 1980)
    StackchanDesk.clear(room)
    size = @ear.read(room)
    [size, StackchanDesk.bytes.byteslice(0, size).scan(/.{132}/mn)]
  end

  def said = @ear.report(0, 1, 2, 3, 4, "port")

  def test_the_report_has_everything
    assert_equal "off,aec:0,barge:0,delay:0,probe:0,aec_us:1,aec_us_max:2,chunk_us:3,chunk_us_max:4,filter:4,ahead:0,wait_ms_max:0,e:0,r:0,n:20,cuts:0,lost:0,port", said
    started(aec: 1, filter: 2, ahead: 1, barge: 1, delay: 1023)
    assert_equal "on,aec:1,barge:1,delay:1023,probe:0,aec_us:5,aec_us_max:6,chunk_us:7,chunk_us_max:8,filter:2,ahead:1,wait_ms_max:0,e:0,r:0,n:20,cuts:0,lost:0,x",
                 @ear.report(1, 5, 6, 7, 8, "x")
    @ear.probe(false)
    assert_match(/\Aprobing,/, said)
  end

  def test_a_shut_ear_does_nothing
    assert_equal [false, -1, false, 0, false, false, false], [@ear.stop, @ear.turn(5), @ear.listen(true), @ear.read(1980), @ear.record_for(1), @ear.probe(false), @ear.listening]
    assert_equal false, listen([2000] * 512, [0] * 256, sounding: true)
    @ear.after(true)
    started
    assert_equal [0, []], read
    assert_equal [], StackchanDesk.calls
  end

  def test_it_opens_once
    assert_equal [true, true], [@ear.start, @ear.listening]
    block([1] * 256)
    assert_equal true, @ear.start
    assert_equal 132, read.first
  end

  def test_the_rank_follows_the_wait_and_the_first_turn_says_it_is_the_first
    @ear.start
    assert_equal [2, 0, 4, 0], [109, 109, 110, 0].map { |ms| @ear.turn(ms) }
    assert_match(/wait_ms_max:110,/, said)
    @ear.set("aec", 1)
    assert_equal [1, 5], [0, 200].map { |ms| @ear.turn(ms) }
    @ear.set("ahead", 1)
    assert_equal 9, @ear.turn(200)
    @ear.stop
    @ear.start
    assert_equal [11, 9], [@ear.turn(7), @ear.turn(3)]
    assert_match(/wait_ms_max:7,/, said)
  end

  def test_a_setting_has_its_limits
    { aec: [0, 1], filter: [1, 4], ahead: [0, 1], barge: [0, 1], delay: [0, 1023], over_noise: [0, 10_000], over_echo: [0, 10_000], leak: [0, 1000] }.each do |name, (least, most)|
      assert_equal [false, true, true, false], [least - 1, least, most, most + 1].map { |value| @ear.set(name.to_s, value) }, name.to_s
    end
    assert_equal [false, false], [@ear.set("nothing", 1), @ear.set("", 0)]
    assert_match(/aec_us:1,.*filter:4,ahead:1/, said)
    barge = @ear.instance_variable_get(:@barge)
    assert_equal [10_000, 10_000, 1000], [barge.over_noise, barge.over_echo, barge.leak]
    %w[aec ahead barge].each { |name| @ear.set(name, 0) }
    assert_match(/barge:0,.*ahead:0/, said)
    @ear.start
    @ear.turn(0)
    assert_equal [0, 4], [@ear.turn(0), @ear.filter]
  end

  def test_the_reference_comes_late_by_the_delay_less_what_the_canceller_spans
    [[0, 0], [32, 0], [33, 1], [500, 468], [1023, 991]].each do |delay, late|
      @ear = StackchanEarLogic.new
      started(delay: delay)
      played = Array.new(6) { noise(512) }
      wanted = ([0] * late + played.flatten).each_slice(512).first(6)
      wanted.zip(played) do |want, reference|
        assert_equal want, before(SILENCE, reference)
        assert_match(/,r:#{loudness(want)},/, said)
      end
    end
  end

  def test_a_new_start_forgets_what_was_played
    started(delay: 544)
    before(SILENCE, noise(512))
    @ear.stop
    @ear.start
    @ear.turn(0)
    assert_equal SILENCE, before(SILENCE, noise(512))
  end

  def test_the_loudness_is_the_root_of_the_mean_square
    started
    [[32_767] * 512, [-32_768] * 512, [3] * 512, [0] * 511 + [127], [127] + [0] * 511, noise(512, 90), noise(512, 30_000)].each do |samples|
      listen(samples, [0] * 256)
      assert_match(/,e:#{loudness(samples)},/, said)
    end
  end

  def test_loud_over_the_robot_is_asked_about_only_while_it_sounds
    started
    assert_equal [true, false], [listen([2000] * 512, [0] * 256, sounding: true), listen([2000] * 512, [0] * 256)]
    before(SILENCE, [2000] * 512)
    assert_equal false, listen([2000] * 512, [0] * 256, sounding: true)
    assert_equal false, listen([20] * 512, [0] * 256, sounding: true)
  end

  def alike(heard, played, step)
    from = 1536 - 512 + 1 - 32 - 3 * step
    pairs = (0...256).step(2).map { |i| [heard[i], played[from + 2 * i]] }
    both = pairs.sum { |a, b| a * b }.abs
    (both * 100.0 / (Math.sqrt(heard.each_slice(2).sum { |a, _| a * a }) * Math.sqrt(pairs.sum { |_, b| b * b }) + 1.0)).to_i
  end

  def test_what_looks_like_the_sound_it_plays_is_measured
    found = [5, 120, 4000].flat_map do |peak|
      Array.new(40) do |n|
        @ear = StackchanEarLogic.new
        started
        played = Array.new(3) { noise(512, peak) }
        played.each { |reference| before(SILENCE, reference) }
        played.flatten!
        step = n % 11
        from = 1024 + 1 - 32 - 3 * step
        other = noise(256, peak)
        sign = n.even? ? 1 : -1
        mixed = Array.new(256) { |i| ((sign * played[from + 2 * i] * (30 + n) + other[i] * 100) / 100.0).round }
        listen(noise(512, 30_000), mixed, sounding: true)
        want = (0..step).map { |s| alike(mixed, played, s) }
        assert_equal want.each_index.map { |i| want[0..i].max < 40 }, (0..step).map { |s| @ear.compare(s) }, "peak #{peak} step #{step} #{want}"
        assert_equal want.max, @ear.instance_variable_get(:@alike)
        want.max
      end
    end
    assert_operator found.count { |percent| percent.between?(37, 42) }, :>, 10
  end

  def test_each_look_begins_from_nothing_alike
    started
    3.times { before(SILENCE, [1000] * 512) }
    listen(SILENCE, [1000] * 256, sounding: true)
    assert_equal [false, 99], [@ear.compare(0), @ear.instance_variable_get(:@alike)]
    listen(SILENCE, [0] * 256, sounding: true)
    assert_true @ear.compare(0)
  end

  def coded(blocks)
    coder = Coder.new
    blocks.map do |samples|
      head = [coder.instance_variable_get(:@predicted), coder.instance_variable_get(:@index)].pack('s<C')
      [head, coder.encode(samples.pack('s<*')).b]
    end
  end

  def parts(blocks) = blocks.map { |data| [data.byteslice(0, 3), data.byteslice(4, 128)] }

  def test_a_block_has_its_start_its_flags_and_the_sound
    started
    sounds = [noise(256), noise(256, 50), [32_767] * 256, noise(256, 20_000)]
    sounds.each { |samples| block(samples) }
    size, blocks = read
    assert_equal [528, coded(sounds)], [size, parts(blocks)]
    assert_equal [0], blocks.map { |data| data.getbyte(3) }.uniq
  end

  def test_the_flags_say_speech_and_sounding
    started
    20.times { block([0] * 256) }
    block([0] * 256, sounding: true)
    block([3000] * 256)
    block([3000] * 256, sounding: true)
    read(20 * 132)
    assert_equal [2, 1, 3], read.last.map { |data| data.getbyte(3) }
  end

  def test_only_whole_blocks_are_read
    started
    3.times { |i| block([i * 100] * 256) }
    assert_equal [0, 132, 264, 0], [131, 263, 1980, 1980].map { |room| read(room).first }
  end

  def test_what_finds_no_room_is_lost_and_the_next_block_says_so
    started
    sounds = Array.new(250) { noise(256) }
    sounds.first(248).each { |samples| block(samples) }
    assert_match(/,lost:0,/, said)
    read(132)
    block(sounds[248])
    assert_match(/,lost:0,/, said)
    2.times { block(noise(256)) }
    assert_match(/,lost:2,/, said)
    _, blocks = read(132 * 300)
    assert_equal 248, blocks.size
    assert_equal coded(sounds.first(249)).drop(1), parts(blocks)
    block(sounds[249])
    block([0] * 256)
    _, late = read
    assert_equal [4, 0], late.map { |data| data.getbyte(3) }
    assert_equal coded(sounds).last, parts(late).first
  end

  def test_a_new_start_codes_from_nothing_and_has_no_gap
    started
    250.times { block(noise(256)) }
    @ear.stop
    @ear.start
    @ear.turn(0)
    sound = noise(256)
    block(sound)
    _, blocks = read
    assert_equal [coded([sound]), 0], [parts(blocks), blocks[0].getbyte(3)]
  end

  def test_a_stop_wipes_what_was_heard
    started
    @ear.record_for(512)
    before(noise(512), noise(512))
    block(noise(256))
    assert_equal true, @ear.stop
    assert_equal [[:duck, 0]], StackchanDesk.calls
    assert_equal [0, 0], [@ear.read(1980), @ear.tape(0, 100)]
    %i[@heard @tape].each { |name| assert_equal [0], @ear.instance_variable_get(name).get_string.bytes.uniq }
    @ear.start
    assert_equal [0, 0], [@ear.read(1980), @ear.tape(0, 100)]
    assert_true @ear.record_for(1)
  end

  def test_what_is_heard_while_it_is_shut_is_not_kept
    started
    listen([3000] * 512, [3000] * 256)
    @ear.stop
    @ear.after(false)
    assert_equal [0], @ear.instance_variable_get(:@heard).get_string.bytes.uniq
  end

  def test_a_new_start_learns_the_room_anew
    started
    20.times { block([3000] * 256) }
    assert_no_match(/,n:20,/, said)
    @ear.stop
    @ear.start
    @ear.turn(0)
    assert_match(/,n:20,/, said)
  end

  def spoken_over(barge:, probing: false)
    started(barge: barge)
    20.times { block([0] * 256) }
    @ear.probe(false) if probing
    calls = Array.new(16) do |i|
      StackchanDesk.calls.clear
      block([3000] * 256, sounding: true)
      StackchanDesk.calls.map { |call| [i, call] }
    end
    calls.flatten(1)
  end

  def test_a_person_lowers_the_sound_and_then_ends_it
    assert_equal [[3, [:duck, 1]], [9, :cut], [9, [:duck, 0]], [13, [:duck, 1]]], spoken_over(barge: 1)
    assert_match(/,cuts:1,/, said)
    StackchanDesk.calls.clear
    block([0] * 256)
    assert_equal [[:duck, 0]], StackchanDesk.calls
  end

  def test_nobody_ends_it_when_not_asked_to_or_in_a_probe
    assert_equal [], spoken_over(barge: 0)
    @ear = StackchanEarLogic.new
    assert_equal [], spoken_over(barge: 1, probing: true)
    assert_match(/,cuts:0,/, said)
  end

  def taped(mic, reference)
    mic.each_slice(512).zip(reference.each_slice(512)) { |a, b| before(a + [0] * (512 - a.size), b + [0] * (512 - b.size)) }
  end

  def tape(at, room)
    StackchanDesk.clear(room)
    size = @ear.tape(at, room)
    [size, StackchanDesk.bytes.byteslice(0, size).unpack('s<*')]
  end

  def test_the_tape_holds_the_microphone_and_then_the_sound
    started(delay: 1000)
    mic = noise(700)
    played = noise(700)
    assert_equal [false, true, true], [@ear.record_for(0), @ear.record_for(1), (before([5] * 512, [6] * 512); @ear.record_for(700))]
    before(mic.first(512), played.first(512))
    assert_equal [0, false], [@ear.tape(0, 10), @ear.record_for(5)]
    before(mic.drop(512) + [9] * 324, played.drop(512) + [9] * 324)
    before([8] * 512, [8] * 512)
    assert_equal [2800, mic + played], tape(0, 4000)
    assert_equal [100, (mic + played)[650, 50]], tape(1300, 100)
    assert_equal [4, played.last(2)], tape(2796, 100)
    assert_equal [0, 0, 0, 0], [@ear.tape(2800, 1), @ear.tape(-1, 1), @ear.tape(0, -1), @ear.tape(0, 0)]
    assert_equal [false, true], [@ear.record_for(64_001), @ear.record_for(64_000)]
  end

  def test_a_probe_is_asked_for_once_and_only_in_silence
    started
    assert_equal [false, true, false, true], [@ear.probe(true), @ear.probe(false), @ear.probe(false), @ear.probing]
    @ear.probe_end
    assert_equal [false, true], [@ear.probing, @ear.probe(false)]
  end

  def test_the_noise_of_the_probe
    seed = 1
    wanted = Array.new(256) { seed = (seed * 25_173 + 13_849) % 65_536; seed / 8 - 4096 }
    found = Array.new(2) { StackchanDesk.clear(260); @ear.probe_noise; StackchanDesk.bytes }
    assert_equal wanted, found.flat_map { |data| data.byteslice(0, 256).unpack('s<*') }
    assert_equal ["\0\0\0\0"], found.map { |data| data.byteslice(256, 4) }.uniq
  end

  def probed(mic, reference, lags)
    started(delay: 77)
    @ear.probe(false)
    @ear.probe_begin
    assert_equal [false, -1], [@ear.probe_heard?, said[/probe:(-?\d+)/, 1].to_i]
    taped(mic, reference)
    assert_true @ear.probe_heard?
    lags.each { |lag| @ear.probe_lag(lag) }
    @ear.probe_score
    [said[/delay:(\d+)/, 1].to_i, said[/probe:(-?\d+)/, 1].to_i]
  end

  def likeness(mic, reference, from, lag, count)
    pairs = Array.new(count) { |i| [mic[from + lag + i], reference[from + i]] }
    both = pairs.sum { |a, b| a * b }.abs
    (both * 100.0 / (Math.sqrt(pairs.sum { |a, _| a * a }) * Math.sqrt(pairs.sum { |_, b| b * b }) + 1.0)).to_i
  end

  def test_the_probe_finds_how_late_its_noise_comes_back
    [[101, 37, 3000, 0.5], [0, 0, 100, -0.7], [3776, 1023, 3000, 0.5], [4000, 30, 3000, 0.9]].each do |still, late, peak, times|
      @ear = StackchanEarLogic.new
      reference = [0] * still + [7] + noise(12_799 - still, peak)
      echo = ([0] * late + reference).first(12_800)
      mic = echo.zip(noise(12_800, peak)).map { |a, b| (a * times + b * 0.3).round }
      lag, score = probed(mic, reference, [late - 2, late - 1, late, late + 1].select { |at| at.between?(0, 1023) })
      assert_equal [late, likeness(mic, reference, [still, 3776].min, late, 8000)], [lag, score]
      assert_operator score, :>, 60
      assert_equal [still, 3776].min, @ear.instance_variable_get(:@from)
    end
  end

  def test_a_second_probe_knows_nothing_of_the_first
    loud = [0] * 500 + noise(12_300)
    quiet = noise(12_800, 100)
    assert_equal [37, 99], probed(([0] * 37 + loud).first(12_800), loud, [10, 37])
    @ear.probe_end
    assert_equal [10, 99], probed(([0] * 10 + quiet).first(12_800), quiet, [10, 37])
    assert_equal 0, @ear.instance_variable_get(:@from)
    @ear.probe_end
    assert_equal [77, 0], probed([0] * 12_800, quiet, [10, 37])
    assert_equal 0, @ear.instance_variable_get(:@best_lag)
  end

  def test_one_click_is_enough_for_the_probe
    [[3, 3, 90], [100, 200, 99], [-100, 200, 99], [30_000, 30_000, 99]].each do |heard, played, score|
      @ear = StackchanEarLogic.new
      assert_equal [5, score], probed([0] * 5 + [heard] + [0] * 12_794, [played] + [0] * 12_799, [4, 5, 6])
    end
  end

  def test_the_first_1000_samples_choose_the_delay
    reference = noise(12_800)
    mic = Array.new(12_800) { |i| i < 1010 ? reference[i - 10].to_i : reference[i - 20] }
    mic[0, 10] = [0] * 10
    lag, score = probed(mic, reference, [10, 20])
    assert_equal [77, likeness(mic, reference, 0, 10, 8000)], [lag, score]
    assert_operator score, :<, 20
  end

  def test_a_delay_is_believed_from_a_likeness_of_20
    reference = noise(12_800)
    other = noise(12_800)
    mixed = (30..50).map { |tenths| reference.zip(other).map { |a, b| (a * tenths / 200.0 + b).round } }
    [[19, 77], [20, 0]].each do |score, delay|
      @ear = StackchanEarLogic.new
      mic = mixed.find { |samples| likeness(samples, reference, 0, 0, 8000) == score }
      assert_equal [delay, score], probed(mic, reference, [0])
    end
  end

  def test_silence_is_no_delay
    assert_equal [77, 0], probed([0] * 12_800, [0] * 12_800, [3, 4])
    assert_equal 3776, @ear.instance_variable_get(:@from)
  end

  def test_a_probe_without_its_whole_tape_says_nothing
    started(delay: 77)
    @ear.probe_begin
    before(noise(512), noise(512))
    @ear.probe_lag(3)
    @ear.probe_score
    assert_match(/delay:77,probe:-1,/, said)
    @ear.stop
    @ear.start
    @ear.record_for(512)
    before(noise(512), noise(512))
    assert_false @ear.probe_heard?
  end
end
