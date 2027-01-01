require 'test/unit'
require 'open3'
require 'tmpdir'
require 'fileutils'

class DuplexTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan-sound')
  BLOCK = 240
  DELAY = 37
  DUCKED = 8231
  KIND = { up2: 0, up6: 1, down3: 2, down2: 3, up3: 4 }.freeze

  class << self
    attr_reader :dir, :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'duplex')
      out, status = Open3.capture2e('cc', '-std=c11', '-Wall', '-Wextra', '-Werror', '-O2', '-pthread', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/duplex_line.c'), File.join(GEM, 'src/stackchan_duplex.c'))
      raise out unless status.success?
    end

    def shutdown
      FileUtils.rm_rf(@dir)
    end
  end

  Run = Struct.new(:chunks, :dout, :lines) do
    def stats
      lines.grep(/^block=/).map { |l| l.split.to_h { |pair| k, v = pair.split('='); [k.to_sym, v.to_i] } }
    end
  end

  Chunk = Struct.new(:at, :mic, :ref)

  def run_line(*commands, delay: DELAY, slot: 0)
    ear = File.join(self.class.dir, 'ear')
    dout = File.join(self.class.dir, 'dout')
    out, err, status = Open3.capture3(self.class.bin, delay.to_s, slot.to_s, ear, dout, stdin_data: commands.join("\n"))
    assert status.success?, "exit #{status.exitstatus} #{err}"
    bytes = File.binread(ear)
    chunks = []
    offset = 0
    while offset < bytes.bytesize
      at, count = bytes.byteslice(offset, 8).unpack('l<l<')
      count = Integer(count)
      samples = bytes.byteslice(offset + 8, count * 4).unpack('s<*')
      chunks << Chunk.new(at, samples[0, count], samples[count, count])
      offset += 8 + count * 4
    end
    Run.new(chunks, File.binread(dout).unpack('s<*'), out.lines(chomp: true))
  end

  def assert_same_offset(chunks, delay: DELAY)
    compared = 0
    before = nil
    chunks.each do |chunk|
      follows = before && (before.at + before.ref.size - chunk.at) % 2**32 == 0
      kept = follows ? before.ref.last(delay) : []
      refs = kept + chunk.ref
      (delay - kept.size...chunk.mic.size).each do |i|
        ref = refs[i + kept.size - delay]
        mic = chunk.mic[i]
        next if ref == 0 || mic == 0
        flunk "at #{chunk.at + i}: mic #{mic} is not ref #{ref} of #{delay} frames before" unless mic == ref
        compared += 1
      end
      before = chunk
    end
    compared
  end

  def test_with_nothing_to_play_the_line_is_silent_and_the_counts_agree
    run = run_line('run 200', 'status')
    assert_equal [0], run.dout.uniq
    assert_equal 200 * BLOCK / 1536, run.chunks.size
    assert_equal (0...run.chunks.size).map { |i| i * 1536 }, run.chunks.map(&:at)
    assert_equal [0], run.chunks.flat_map { |c| c.mic + c.ref }.uniq
    assert_equal({ block: 200, skip: 0, resync: 0, starved: 0, ear_drop: 0, drained: 1, level: 0, room: 8192 }, run.stats.last)
  end

  def test_the_mic_hears_the_ref_after_exactly_the_delay_of_the_line
    [0, 1, 37, 1023].each do |delay|
      run = run_line('feed 1', 'run 300', delay: delay)
      compared = assert_same_offset(run.chunks, delay: delay)
      assert_equal 300 * BLOCK / 1536 * 1536 - 6 * BLOCK - delay, compared
    end
  end

  def test_the_mic_is_taken_from_the_chosen_slot
    run = run_line('feed 1', 'run 100', slot: 1)
    assert_equal 100 * BLOCK / 1536 * 1536 - 6 * BLOCK - DELAY, assert_same_offset(run.chunks)
  end

  def test_missed_callbacks_of_both_sides_leave_the_offset_as_it_was
    commands = ['feed 1', 'run 50']
    (1..5).each { |k| commands.push("miss both #{k}", 'run 80') }
    run = run_line(*commands, 'status')
    assert_operator assert_same_offset(run.chunks), :>, 400 * BLOCK * 9 / 10
    assert_equal 2 * (1 + 2 + 3 + 4), run.stats.last[:skip]
    assert_equal 2, run.stats.last[:resync]
    assert_equal 0, run.stats.last[:ear_drop]
    assert_equal (0...run.chunks.size).map { |i| i * 1536 }, run.chunks.map(&:at)
  end

  def test_missed_callbacks_of_one_side_leave_the_offset_as_it_was
    %w[tx rx].each do |side|
      commands = ['feed 1', 'run 50']
      (1..5).each { |k| commands.push("miss #{side} #{k}", 'run 80') }
      run = run_line(*commands, 'status')
      assert_operator assert_same_offset(run.chunks), :>, 400 * BLOCK * 9 / 10, side
      assert_equal 10, run.stats.last[:skip], side
      assert_equal 1, run.stats.last[:resync], side
    end
  end

  def test_a_gap_longer_than_the_ring_leaves_the_offset_as_it_was
    run = run_line('feed 1', 'run 100', 'miss both 100', 'run 300', 'status')
    assert_operator assert_same_offset(run.chunks), :>, 200 * BLOCK
    assert_equal 2, run.stats.last[:resync]
    assert_equal 0, run.stats.last[:skip]
  end

  def test_an_ear_that_stops_for_300_ms_loses_frames_of_both_and_keeps_the_offset
    run = run_line('feed 1', 'run 100', 'ear 0', 'run 60', 'ear 1', 'run 100', 'status')
    assert_operator run.stats.last[:ear_drop], :>, 0
    jumps = run.chunks.each_cons(2).map { |a, b| b.at - a.at - 1536 }
    assert_equal run.stats.last[:ear_drop], jumps.sum
    assert_operator assert_same_offset(run.chunks), :>, 150 * BLOCK
  end

  def test_the_offset_holds_when_the_counters_wrap
    wrap = 2**32 / BLOCK - 30
    run = run_line("start_at #{wrap}", 'feed 1', 'run 100', 'miss both 3', 'run 50', 'ear 0', 'run 60', 'ear 1', 'run 100', 'status')
    assert_operator assert_same_offset(run.chunks), :>, 200 * BLOCK
    assert_equal 6, run.stats.last[:skip]
    assert_equal 0, run.stats.last[:starved]
  end

  def test_an_ear_on_another_core_never_gets_a_chunk_that_was_written_over
    run = run_line('stress 40000', 'status')
    assert_operator run.chunks.size, :>, 0
    assert_operator assert_same_offset(run.chunks), :>, 0
  end

  def test_a_sound_is_drained_only_after_the_ring_and_the_dma_are_empty
    run = run_line("sound #{4 * BLOCK} 1000", 'end', *['status', 'run 1'] * 14, 'status')
    drained = run.stats.map { |s| s[:drained] }
    last = run.dout.rindex { |s| s != 0 } / BLOCK
    assert_equal drained.index(1), drained.rindex(0) + 1
    assert_equal last + 1, drained.index(1)
    assert_equal 4 * BLOCK, run.dout.count(1000)
    assert_equal 6, run.dout.index(1000) / BLOCK
  end

  def test_a_full_play_ring_takes_no_more
    run = run_line('sound 9000 5', 'status')
    assert_equal 'accepted=8192', run.lines.first
    assert_equal 0, run.stats.last[:room]
  end

  def test_a_flush_empties_the_play_ring
    run = run_line('sound 8000 1000', 'run 5', 'flush', 'run 1', 'status', 'run 10', 'status')
    assert_equal 5 * BLOCK, run.dout.count(1000)
    assert_equal 8192, run.stats.first[:room]
    assert_equal 1, run.stats.last[:drained]
    assert_equal 0, run.stats.last[:starved]
  end

  def test_ducked_sound_is_12_db_down_and_the_ref_is_what_was_played
    run = run_line("gain #{DUCKED}", 'feed 1', 'run 100')
    assert_operator run.dout.map(&:abs).max, :<=, (8000 * DUCKED + 16_384) / 32_768
    assert_operator run.dout.map(&:abs).max, :>, 1900
    assert_operator assert_same_offset(run.chunks), :>, 88 * BLOCK
  end

  def test_starved_counts_a_sound_cut_in_the_middle_and_no_other_silence
    ended = run_line('sound 1000 500', 'end', 'run 20', 'sound 1000 500', 'end', 'run 20', 'status')
    assert_equal 0, ended.stats.last[:starved]
    ended_late = run_line("sound #{2 * BLOCK} 500", 'run 8', 'end', 'run 1', 'sound 1000 500', 'end', 'run 20', 'status')
    assert_equal 0, ended_late.stats.last[:starved]
    cut = run_line('sound 1000 500', 'run 20', 'status', 'sound 1000 500', 'run 20', 'end', 'run 1', 'status')
    assert_equal [0, 1], cut.stats.map { |s| s[:starved] }
  end

  def test_the_level_is_of_what_is_played_six_blocks_ago
    commands = ['run 10', "sound #{20 * BLOCK} 3000", 'end']
    commands += ['run 1', 'status'] * 40
    run = run_line(*commands)
    levels = run.stats.map { |s| s[:level] }
    assert_equal 6, levels.index { |l| l > 0 }
    assert_equal 100, levels.max
    assert_equal 0, levels.last
  end

  def test_a_tone_from_24k_reaches_16k_at_its_own_loudness_and_alone
    assert_clean_tone(through(tone(440, 24_000), :up2, :down3), 440, 16_000)
  end

  def test_a_tone_from_8k_reaches_16k_at_its_own_loudness_and_alone
    assert_clean_tone(through(tone(440, 8_000), :up6, :down3), 440, 16_000)
    assert_clean_tone(through(tone(3_000, 8_000), :up6, :down3), 3_000, 16_000)
  end

  def test_a_tone_from_16k_reaches_16k_through_the_line_at_its_own_loudness_and_alone
    assert_clean_tone(through(tone(440, 16_000), :up3, :down3), 440, 16_000)
    assert_clean_tone(through(tone(3_000, 16_000), :up3, :down3), 3_000, 16_000)
  end

  def test_a_tone_from_16k_reaches_8k_at_its_own_loudness_and_alone
    assert_clean_tone(through(tone(440, 16_000), :down2), 440, 8_000)
  end

  def test_what_a_lower_rate_cannot_hold_is_not_folded_into_it
    { down3: [10_000, 48_000], down2: [5_000, 16_000] }.each do |kind, (hz, rate)|
      out = through(tone(hz, rate), kind)[200..]
      assert_operator db(rms(out) / rms(tone(hz, rate))), :<=, -50, kind.to_s
    end
  end

  def test_the_samples_do_not_depend_on_how_the_input_is_cut
    KIND.each_key do |kind|
      wave = tone(440, 8_000)
      assert_equal through(wave, kind, most: 1), through(wave, kind, most: 977), kind.to_s
    end
  end

  def test_a_full_scale_input_cannot_overflow_the_32_bit_sum
    KIND.each do |kind, number|
      out, status = Open3.capture2(self.class.bin, 'weight', number.to_s)
      assert status.success?
      assert_operator Integer(out) * 32_768 + 2**13, :<, 2**31, kind.to_s
    end
  end

  def test_full_scale_does_not_wrap_around
    square = Array.new(8000) { |i| (i / 100).even? ? 32_767 : -32_768 }
    KIND.each_key do |kind|
      out = through(square, kind)
      steps = out.each_cons(2).map { |a, b| (a - b).abs }
      assert_operator steps.max, :<, 60_000, kind.to_s
    end
  end

  private

  def tone(hz, rate, peak = 10_000)
    Array.new(rate) { |i| (peak * Math.sin(2 * Math::PI * hz * i / rate)).round }
  end

  def through(samples, *kinds, most: 317)
    kinds.reduce(samples) do |wave, kind|
      out, status = Open3.capture2(self.class.bin, 'resample', KIND.fetch(kind).to_s, most.to_s, stdin_data: wave.pack('s<*'), binmode: true)
      assert status.success?
      out.unpack('s<*')
    end
  end

  def rms(samples)
    Math.sqrt(samples.sum { |s| s * s.to_f } / samples.size)
  end

  def db(ratio)
    20 * Math.log10(ratio)
  end

  def assert_clean_tone(samples, hz, rate)
    assert_in_delta rate, samples.size, 1
    window = samples[rate / 4, rate / 2]
    sine, cosine = [:sin, :cos].map do |f|
      window.each_with_index.sum { |s, i| s * Math.public_send(f, 2 * Math::PI * hz * i / rate) } * 2 / window.size
    end
    rest = window.each_with_index.map do |s, i|
      s - sine * Math.sin(2 * Math::PI * hz * i / rate) - cosine * Math.cos(2 * Math::PI * hz * i / rate)
    end
    amplitude = Math.hypot(sine, cosine)
    assert_in_delta 0, db(amplitude / 10_000), 1
    assert_operator db(rms(rest) * Math.sqrt(2) / amplitude), :<=, -50
  end
end
