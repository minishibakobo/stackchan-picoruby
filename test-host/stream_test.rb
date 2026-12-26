require 'test/unit'
require 'open3'
require 'tmpdir'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm'

class StreamTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan-sound')

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'stream')
      out, status = Open3.capture2e('cc', '-std=gnu99', '-Wall', '-Werror', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/stream_player.c'), *%w[stream adpcm].map { |name| File.join(GEM, "src/stackchan_#{name}.c") })
      raise out unless status.success?
    end

    def shutdown
      FileUtils.rm_rf(@dir)
    end
  end

  def play(adpcm, chunk:, every:, finish: true, stop_at: 0, cut_at: 0)
    out, err, status = Open3.capture3(self.class.bin, chunk.to_s, every.to_s, finish ? '1' : '0', stop_at.to_s, cut_at.to_s, stdin_data: adpcm, binmode: true)
    assert status.success?, err
    [out.unpack('s<*'), err]
  end

  def tone(count, peak = 1000)
    Array.new(count) { |i| (peak * Math.sin(i * 2 * Math::PI * 440 / 8000)).round }
  end

  def ulaw(samples)
    samples.map do |s|
      sign = s < 0 ? 0x80 : 0
      mag = [s.abs, 32635].min + 0x84
      exp = (mag >> 7).bit_length - 1
      ~(sign | (exp << 4) | ((mag >> (exp + 3)) & 15)) & 0xFF
    end.pack('C*')
  end

  def sound(pcm)
    first = pcm.index { |s| s != 0 } or return []
    pcm[first..pcm.rindex { |s| s != 0 }]
  end

  def test_what_the_controller_encodes_comes_out_as_the_same_wave
    wave = tone(16_000)
    pcm, err = play(StackChan::Controller::Adpcm.new.encode(ulaw(wave)), chunk: 2048, every: 5)
    start = pcm.index { |s| s != 0 }.to_i
    error = wave.each_with_index.sum { |s, i| (s - pcm[start - 1 + i].to_i)**2 } / wave.size.to_f
    assert_operator Math.sqrt(error), :<, 40
    assert_match(/late:0,gone:0/, err)
  end

  def test_a_sound_longer_than_the_ring_plays_to_its_end
    adpcm = StackChan::Controller::Adpcm.new.encode(ulaw(tone(160_000)))
    pcm, err = play(adpcm, chunk: 2048, every: 10)
    assert_in_delta 160_000, sound(pcm).size, 200
    assert_match(/late:0,gone:0,played_ms:20000/, err)
  end

  def test_a_slow_sender_makes_gaps_and_loses_nothing
    adpcm = StackChan::Controller::Adpcm.new.encode(ulaw(tone(40_000)))
    pcm, err = play(adpcm, chunk: 2048, every: 60)
    assert_match(/late:[1-9]\d*,gone:0/, err)
    assert_operator sound(pcm).size, :>, 40_000
    assert_match(/played_ms:50\d\d/, err)
  end

  def test_a_sound_shorter_than_what_is_kept_ahead_plays_when_it_is_finished
    pcm, = play(StackChan::Controller::Adpcm.new.encode(ulaw(tone(800))), chunk: 2048, every: 5)
    assert_in_delta 800, sound(pcm).size, 20
  end

  def test_a_sender_that_goes_away_ends_the_sound
    _, err = play(StackChan::Controller::Adpcm.new.encode(ulaw(tone(16_000))), chunk: 2048, every: 5, finish: false)
    assert_match(/idle,late:1,gone:1/, err)
  end

  def test_a_stopped_sound_ends_at_once_with_the_ring_still_full
    adpcm = StackChan::Controller::Adpcm.new.encode(ulaw(tone(80_000)))
    pcm, err = play(adpcm, chunk: 2048, every: 5, stop_at: 300)
    assert_match(/idle,late:0,gone:0/, err)
    assert_operator sound(pcm).size, :<=, 300 * 128
    assert_operator pcm.size - 1 - pcm.rindex { |s| s != 0 }, :>=, 1440
  end

  def test_silence_follows_the_sound_for_longer_than_the_dma_holds
    pcm, = play(StackChan::Controller::Adpcm.new.encode(ulaw(tone(8_000))), chunk: 2048, every: 5)
    assert_operator pcm.size - 1 - pcm.rindex { |s| s != 0 }, :>=, 1440
  end

  def test_a_sound_someone_talked_over_ends_and_says_so
    adpcm = StackChan::Controller::Adpcm.new.encode(ulaw(tone(80_000)))
    pcm, err = play(adpcm, chunk: 2048, every: 5, cut_at: 300)
    assert_match(/idle,late:0,gone:0,played_ms:\d+,cut:1,finishes:1/, err)
    assert_operator pcm.size, :<=, 300 * 128
  end

  def test_the_output_is_told_once_that_the_sound_is_over
    _, err = play(StackChan::Controller::Adpcm.new.encode(ulaw(tone(8_000))), chunk: 2048, every: 5)
    assert_match(/cut:0,finishes:1/, err)
  end
end
