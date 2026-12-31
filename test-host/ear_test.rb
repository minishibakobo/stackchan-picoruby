require 'test/unit'
require 'open3'
require 'tmpdir'
require_relative 'logic_library'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/hearing'

class EarTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan-sound')
  LINE = 1536
  BLOCK = 132
  Adpcm = StackChan::Controller::Adpcm

  class << self
    attr_reader :bin, :dir

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'ear')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-O2', '-Wall', '-Wextra', '-Werror', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/ear_line.c'),
                                    *%w[ear duplex].map { |name| File.join(GEM, "src/stackchan_#{name}.c") }, *LogicLibrary.cc_args)
      raise out unless status.success?
    end

    def shutdown = FileUtils.rm_rf(@dir)
  end

  def tape = File.join(self.class.dir, 'tape')

  def listen(mic, reference: nil, reads: true, sounding: false, waited_ms: 32, live: nil, **settings)
    reference ||= [0] * mic.size
    out, err, status = Open3.capture3({ 'TAPE' => tape, 'WAITED_MS' => waited_ms.to_s, 'LIVE' => live&.to_s }, self.class.bin, 'listen', reads ? '1' : '0', sounding ? '1' : '0',
                                      *settings.flat_map { |k, v| [k.to_s, v.to_s] },
                                      stdin_data: mic.zip(reference).flatten.pack('s<*'), binmode: true)
    assert status.success?, "#{status} #{err}"
    [out.scan(/.{#{BLOCK}}/mn), err]
  end

  def tone(chunks, hz: 440, peak: 4000)
    Array.new(chunks * LINE) { |i| (peak * Math.sin(i * 2 * Math::PI * hz / 48_000)).round }
  end

  def noise(chunks, peak: 4000)
    random = Random.new(3)
    held = 0
    Array.new(chunks * LINE) { |i| i % 6 == 0 ? held = random.rand(-peak..peak) : held }
  end

  def pcm(block) = Adpcm.decode(block).unpack('s<*')
  def rms(samples) = Math.sqrt(samples.sum { |s| s * s } / samples.size.to_f)

  def fit(samples, hz, rate)
    a = samples.each_with_index.sum { |s, i| s * Math.sin(2 * Math::PI * hz * i / rate) } * 2 / samples.size
    b = samples.each_with_index.sum { |s, i| s * Math.cos(2 * Math::PI * hz * i / rate) } * 2 / samples.size
    samples.each_with_index.map { |s, i| s - a * Math.sin(2 * Math::PI * hz * i / rate) - b * Math.cos(2 * Math::PI * hz * i / rate) }
  end

  def test_what_the_microphone_hears_comes_out_of_the_blocks
    blocks, err = listen(tone(50, peak: 1000))
    assert_equal 50, blocks.size
    heard = blocks.flat_map { |b| pcm(b) }
    assert_in_delta 1000 / Math.sqrt(2), rms(heard[2000..]), 25
    assert_operator rms(fit(heard[2000, 8000], 440, 8000)), :<, 40
    assert_match(/lost:0/, err)
  end

  def test_what_a_live_viewer_hears_is_the_same_block_without_the_echo_canceller_or_a_cut
    mic = tone(50, peak: 8000)
    blocks, err = listen(mic, reference: tone(50, hz: 700), reads: false, sounding: true, live: 1000, aec: 1, barge: 1, over_noise: 0, over_echo: 0)
    assert_equal 50, blocks.size
    assert_in_delta 8000 / Math.sqrt(2), rms(blocks.drop(8).flat_map { |b| pcm(b) }), 200
    assert_match(/ducks:0,cut_calls:0,aec_runs:0,.*lives:50/, err)
  end

  def test_the_microphone_closes_with_the_live_picture_without_waiting_for_the_vm
    blocks, err = listen(tone(50), reads: false, live: 20)
    assert_equal 20, blocks.size
    assert_match(/listening:0/, err)
  end

  def test_what_is_heard_for_a_conversation_never_reaches_a_viewer
    _, err = listen(tone(10))
    assert_match(/lives:0/, err)
  end

  def test_every_block_can_be_read_without_the_ones_before_it
    blocks, = listen(tone(50))
    joined = blocks.flat_map { |b| pcm(b) }
    assert_equal joined[30 * 256, 256], pcm(blocks[30])
  end

  def test_blocks_nobody_reads_are_dropped_and_the_next_one_says_so
    blocks, err = listen(tone(300), reads: false)
    assert_equal 248, blocks.size
    assert_match(/lost:52/, err)
  end

  def test_the_flags_tell_speech_and_the_robots_own_sound
    blocks, = listen([0] * (30 * LINE) + tone(10), sounding: true)
    flags = blocks.map { |b| b.getbyte(3) }
    assert_equal [2], flags.first(30).uniq
    assert_equal [3], flags[32, 8].uniq
  end

  def test_the_first_thing_heard_in_a_noisy_room_is_the_person_and_not_the_room
    [200, 400].each do |room|
      spoken = noise(140, peak: room)
      voice = noise(40, peak: 6000)
      (60 * LINE...100 * LINE).each { |i| spoken[i] = voice[i - 60 * LINE] }
      hearing = StackChan::Controller::Hearing.new
      blocks, = listen(spoken)
      ended = blocks.index { |block| hearing.feed(block.to_s); hearing.done? }
      assert_in_delta 122, ended, 3, "room of #{room}"
      assert_in_delta 12 + 40 + 22, hearing.take.bytesize / BLOCK, 3
    end
  end

  def test_the_echo_goes_when_the_delay_is_right
    wave = noise(60)
    lag = 300
    late = [0] * (lag * 3) + wave[0...-lag * 3]
    mic = late.map { |s| s / 2 }
    right, err = listen(mic, reference: wave, sounding: true, aec: 1, delay: lag + 32)
    wrong, = listen(mic, reference: wave, sounding: true, aec: 1, delay: lag + 48)
    plain, = listen(mic, reference: wave, sounding: true)
    loud = ->(blocks) { rms(blocks.drop(10).flat_map { |b| pcm(b) }) }
    assert_operator loud.(right), :<, loud.(plain) / 30
    assert_operator loud.(wrong), :>, loud.(plain) / 3
    assert_match(/aec:1/, err)
    assert_match(/aec_runs:60/, err)
  end

  def test_the_ear_leaves_its_core_to_the_vm_until_two_thirds_of_its_ring_wait
    ranks = [32, 105, 110, 160].map { |ms| listen(tone(1), waited_ms: ms).last[/rank:(\d)/, 1].to_i }
    assert_equal [0, 0, 1, 1], ranks
    assert_match(/wait_ms_max:160,/, listen(tone(1), waited_ms: 160).last)
  end

  def test_the_ear_goes_ahead_of_the_vm_when_told_to
    _, err = listen(tone(1), ahead: 1)
    assert_match(/ahead:1,/, err)
    assert_match(/rank:2,/, err)
  end

  def test_the_canceller_opens_with_the_filter_that_was_set
    assert_match(/filter:4,.*taps:4$/, listen(tone(1), aec: 1).last)
    assert_match(/filter:2,.*taps:2$/, listen(tone(1), filter: 2, aec: 1).last)
  end

  def test_the_tape_holds_the_microphone_then_the_reference
    listen(tone(40), reference: tone(40, hz: 1000, peak: 2000))
    samples = File.binread(tape).unpack('s<*')
    assert_equal 32_000, samples.size
    assert_in_delta 4000 / Math.sqrt(2), rms(samples[1000...16_000]), 60
    assert_in_delta 2000 / Math.sqrt(2), rms(samples[17_000..]), 60
  end

  def test_someone_who_speaks_over_the_robot_cuts_it_only_when_asked_to
    silence_then_voice = [0] * (40 * LINE) + tone(20)
    robot = noise(60, peak: 1000)
    _, off = listen(silence_then_voice, reference: robot, sounding: true)
    _, on = listen(silence_then_voice, reference: robot, sounding: true, barge: 1)
    assert_match(/ducks:0,cut_calls:0/, off)
    assert_match(/ducks:[1-9]\d*,cut_calls:1/, on)
  end

  MELODY = [523, 587, 659, 698, 784, 880, 988, 1047].freeze

  def melody(peak: 1000)
    MELODY.flat_map { |hz| Array.new(28_800) { |i| (peak * Math.sin(2 * Math::PI * hz * i / 48_000)).round } }
  end

  def through_the_air(wave, times:, lag: 18)
    late = [0] * (lag * 3) + wave
    wave.each_index.map { |i| (late[i] * times).round.clamp(-32_768, 32_767) }
  end

  def test_a_melody_the_canceller_leaves_in_the_microphone_does_not_stop_itself
    wave = melody
    [0.5, 2, 8].each do |times|
      _, err = listen(through_the_air(wave, times: times), reference: wave, sounding: true, barge: 1)
      assert_match(/ducks:0,cut_calls:0/, err)
    end
  end

  def test_its_own_sound_is_known_at_every_delay_it_looks_for_and_at_no_other
    wave = noise(60, peak: 1000)
    stops = [0, 3, 6, 24, 45, 90].map do |lag|
      sound = through_the_air(wave, times: 0.5, lag: lag).each_with_index.map { |s, i| i < 40 * LINE ? s / 20 : s * 8 }
      listen(sound, reference: wave, sounding: true, barge: 1).last[/cut_calls:(\d+)/, 1].to_i
    end
    assert_equal [0, 0, 0, 0, 0, 1], stops
  end

  def test_someone_who_speaks_over_a_melody_stops_it
    wave = melody
    voice = noise(150, peak: 6000)
    mic = through_the_air(wave, times: 0.5).each_with_index.map { |s, i| i < 60 * LINE ? s : (s + voice[i]).clamp(-32_768, 32_767) }
    _, err = listen(mic, reference: wave, sounding: true, barge: 1)
    assert_match(/cut_calls:1/, err)
  end

  def test_the_probe_finds_the_delay_of_the_air
    [0, 41, 333, 900].each do |lag|
      out, status = Open3.capture2(self.class.bin, 'probe', (lag * 3).to_s)
      assert status.success?, status.to_s
      assert_in_delta lag, out[/delay:(\d+)/, 1].to_i, 1
      assert_operator out[/probe:(\d+)/, 1].to_i, :>, 90
      assert_match(/raised:0$/, out)
    end
  end

  def test_the_probe_keeps_the_delay_when_it_hears_nothing_of_itself
    out, = Open3.capture2(self.class.bin, 'probe', (3000 * 3).to_s)
    assert_match(/delay:0,probe:\d,/, out)
  end

  def test_a_probe_whose_microphone_is_shut_midway_raises_nothing_and_keeps_the_delay
    out, status = Open3.capture2(self.class.bin, 'probe', '54', '1')
    assert status.success?, status.to_s
    assert_match(/\Aoff,.*delay:0,probe:-1,.*raised:0$/, out)
  end

  def test_an_unknown_setting_or_a_value_out_of_range_is_refused
    [%w[nothing 1], %w[delay 1024], %w[aec 2], %w[filter 0], %w[filter 5], %w[ahead 2]].each do |pair|
      _, _, status = Open3.capture3({ 'TAPE' => tape }, self.class.bin, 'listen', '1', '0', *pair, stdin_data: '')
      assert_equal 4, status.exitstatus
    end
  end
end
