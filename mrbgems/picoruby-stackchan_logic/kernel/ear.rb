class StackchanEarLogic
  FRAME_BYTES   = 1024
  FRAMES        = 512
  PAST_BYTES    = 4096
  EARLY         = 32
  LONGEST_DELAY = 1023
  BLOCK_SAMPLES = 256
  BLOCK_BYTES   = 132
  BLOCKS        = 248
  TAPE_SAMPLES  = 64_000
  IN_PSRAM      = 16_640

  SPEECH   = 1
  SOUNDING = 2
  GAP      = 4

  PROBE_SAMPLES = 12_800
  PROBE_WINDOW  = 8000
  PROBE_SEARCH  = 1000
  PROBE_CLEAR   = 20
  NOISE_SAMPLES = 128

  HALF_DELAY    = 32
  LAG_STEP      = 3
  COMPARE_EVERY = 2

  IDLE  = -1
  FRESH = 2

  AFTER_VM  = 0
  BESIDE_VM = 4
  AHEAD_VM  = 8
  BEHIND_MS = 110

  LONGEST_FILTER = 4

  def initialize
    @heard = IO::Buffer.new(BLOCKS * BLOCK_BYTES)
    @tape = IO::Buffer.new(TAPE_SAMPLES * 4)
    @past = IO::Buffer.new(IN_PSRAM)
    @frame = IO::Buffer.new(FRAME_BYTES)
    @coder = StackchanAdpcm.new
    @barge = StackchanBarge.new
    @listening = false
    @plain = false
    @fresh = false
    @aec = false
    @filter = LONGEST_FILTER
    @ahead = false
    @waited = 0
    @barging = false
    @delay = 0
    @first = 0
    @kept = 0
    @gap = false
    @tape_at = 0
    @tape_length = 0
    @probing = false
    @score = 0
    @noise = 1
    @from = 0
    @best = 0.0
    @best_lag = 0
    @cleaned = 0
    @reference = 0
    @aligned = 0
    @louder = false
    @alike = 0
    @voice = 0.0
    @cuts = 0
    @lost = 0
  end

  attr_reader :listening, :probing, :filter, :plain

  def start(plain)
    return plain == @plain if @listening
    @plain = plain
    @first = 0
    @kept = 0
    @fresh = true
    @listening = true
  end

  def stop
    return false unless @listening
    @listening = false
    @plain = false
    @kept = 0
    @tape_length = 0
    @tape_at = 0
    @heard.clear
    @tape.clear
    StackchanDesk.stackchan_ear_port_duck(0)
    true
  end

  def turn(waited_ms)
    return IDLE unless @listening
    @waited = waited_ms if waited_ms > @waited || @fresh
    want = (@aec && !@plain ? 1 : 0) + rank(waited_ms)
    return want unless @fresh
    @fresh = false
    @past.clear
    @barge.reset
    @coder.reset
    @gap = false
    want + FRESH
  end

  def before
    record
    later = @delay > EARLY ? @delay - EARLY : 0
    @past.copy(@past, 0, PAST_BYTES - FRAME_BYTES, FRAME_BYTES)
    StackchanDesk.stackchan_desk_take(@past, PAST_BYTES - FRAME_BYTES, FRAME_BYTES, FRAME_BYTES)
    from = PAST_BYTES - FRAME_BYTES - 2 * later
    @aligned = from
    @reference = loudness(@past, from)
    StackchanDesk.stackchan_desk_give(@past, from, FRAME_BYTES, FRAME_BYTES)
  end

  def listen(sounding)
    return false unless @listening
    StackchanDesk.stackchan_desk_take(@frame, 0, FRAME_BYTES, 0)
    @cleaned = loudness(@frame, 0)
    StackchanDesk.stackchan_desk_take(@frame, 0, BLOCK_SAMPLES * 2, FRAME_BYTES)
    @alike = 0
    @louder = @barge.hear(@cleaned, @reference)
    @louder && sounding
  end

  def compare(step)
    from = @aligned + 2 * (1 - HALF_DELAY - LAG_STEP * step)
    both = 0
    both_low = 0
    played = 0
    played_low = 0
    i = 0
    while i < BLOCK_SAMPLES
      sample = @past.get_value(:s16, from + 4 * i)
      product = @frame.get_value(:s16, 2 * i) * sample
      both += product >> 14
      both_low += product & 16_383
      product = sample * sample
      played += product >> 14
      played_low += product & 16_383
      i += COMPARE_EVERY
    end
    @voice = voice_weight if step == 0
    sum = whole(both, both_low)
    sum = -sum if sum < 0.0
    alike = (sum * 100.0 / (@voice * Math.sqrt(whole(played, played_low)) + 1.0)).to_i
    @alike = alike if alike > @alike
    @alike < StackchanBarge::ALIKE
  end

  def after(sounding)
    return unless @listening
    action = @barge.feed(@louder, @alike, sounding)
    answer(action) if @barging && !@probing && !@plain
    keep((@barge.speech ? SPEECH : 0) | (sounding ? SOUNDING : 0))
  end

  def read(room)
    return 0 unless @listening
    bytes = 0
    while bytes + BLOCK_BYTES <= room && @kept > 0
      StackchanDesk.stackchan_desk_give(@heard, @first * BLOCK_BYTES, BLOCK_BYTES, bytes)
      @first = (@first + 1) % BLOCKS
      @kept -= 1
      bytes += BLOCK_BYTES
    end
    bytes
  end

  def set(name, value)
    return false if value < 0
    case name
    when "aec"
      return false if value > 1
      @aec = value == 1
    when "filter"
      return false if value < 1 || value > LONGEST_FILTER
      @filter = value
    when "ahead"
      return false if value > 1
      @ahead = value == 1
    when "barge"
      return false if value > 1
      @barging = value == 1
    when "delay"
      return false if value > LONGEST_DELAY
      @delay = value
    when "over_noise"
      return false if value > 10_000
      @barge.over_noise = value
    when "over_echo"
      return false if value > 10_000
      @barge.over_echo = value
    when "leak"
      return false if value > 1000
      @barge.leak = value
    else
      return false
    end
    true
  end

  def record_for(samples)
    return false if !@listening || samples < 1 || samples > TAPE_SAMPLES || @tape_at < @tape_length
    @tape_at = 0
    @tape_length = samples
    true
  end

  def tape(at, room)
    bytes = @tape_length * 4
    return 0 if bytes == 0 || @tape_at < @tape_length || at < 0 || at >= bytes || room < 0
    take = room < bytes - at ? room : bytes - at
    StackchanDesk.stackchan_desk_give(@tape, at, take, 0)
    take
  end

  def probe(sounding)
    return false if !@listening || @probing || sounding
    @probing = true
  end

  def probe_begin
    @score = -1
    record_for(PROBE_SAMPLES)
  end

  def probe_noise
    i = 0
    while i < NOISE_SAMPLES
      @noise = (@noise * 25_173 + 13_849) & 65_535
      @frame.set_value(:s16, 2 * (BLOCK_SAMPLES + i), (@noise >> 3) - 4096)
      i += 1
    end
    StackchanDesk.stackchan_desk_give(@frame, BLOCK_SAMPLES * 2, NOISE_SAMPLES * 2, 0)
  end

  def probe_heard?
    return false unless taped?
    last = PROBE_SAMPLES - PROBE_WINDOW - LONGEST_DELAY - 1
    @from = 0
    @from += 1 while @from < last && @tape.get_value(:s16, 2 * (PROBE_SAMPLES + @from)) == 0
    @best = 0.0
    @best_lag = 0
    true
  end

  def probe_lag(lag)
    return unless taped?
    sum = product(@from + lag, PROBE_SAMPLES + @from, PROBE_SEARCH)
    sum = -sum if sum < 0.0
    return unless sum > @best
    @best = sum
    @best_lag = lag
  end

  def probe_score
    return unless taped?
    mic = @from + @best_lag
    reference = PROBE_SAMPLES + @from
    sum = product(mic, reference, PROBE_WINDOW)
    sum = -sum if sum < 0.0
    @score = (sum * 100.0 / (Math.sqrt(product(mic, mic, PROBE_WINDOW)) * Math.sqrt(product(reference, reference, PROBE_WINDOW)) + 1.0)).to_i
    @delay = @best_lag if @score >= PROBE_CLEAR
  end

  def probe_end
    @probing = false
  end

  def report(aec, aec_us, aec_us_max, chunk_us, chunk_us_max, port)
    state = @probing ? "probing" : (@listening ? "on" : "off")
    "#{state},aec:#{aec},barge:#{@barging ? 1 : 0},delay:#{@delay},probe:#{@score},aec_us:#{aec_us},aec_us_max:#{aec_us_max}," \
      "chunk_us:#{chunk_us},chunk_us_max:#{chunk_us_max},filter:#{@filter},ahead:#{@ahead ? 1 : 0},wait_ms_max:#{@waited}," \
      "e:#{@cleaned},r:#{@reference},n:#{@barge.noise},cuts:#{@cuts},lost:#{@lost},#{port}"
  end

  private

  def rank(waited_ms)
    return AHEAD_VM if @ahead
    waited_ms < BEHIND_MS ? AFTER_VM : BESIDE_VM
  end

  def voice_weight
    high = 0
    low = 0
    i = 0
    while i < BLOCK_SAMPLES
      sample = @frame.get_value(:s16, 2 * i)
      square = sample * sample
      high += square >> 14
      low += square & 16_383
      i += COMPARE_EVERY
    end
    Math.sqrt(whole(high, low))
  end

  def loudness(buffer, at)
    high = 0
    low = 0
    i = 0
    while i < FRAMES
      sample = buffer.get_value(:s16, at + 2 * i)
      square = sample * sample
      high += square >> 14
      low += square & 16_383
      i += 1
    end
    Math.sqrt(whole(high, low) / FRAMES).to_i
  end

  def whole(high, low) = high.to_f * 16_384.0 + low.to_f

  def taped? = @tape_length == PROBE_SAMPLES && @tape_at == PROBE_SAMPLES

  def product(a, b, count)
    high = 0
    low = 0
    i = 0
    while i < count
      square = @tape.get_value(:s16, 2 * (a + i)) * @tape.get_value(:s16, 2 * (b + i))
      high += square >> 14
      low += square & 16_383
      i += 1
    end
    whole(high, low)
  end

  def record
    return if @tape_at >= @tape_length
    left = @tape_length - @tape_at
    bytes = 2 * (left < FRAMES ? left : FRAMES)
    StackchanDesk.stackchan_desk_take(@tape, 2 * @tape_at, bytes, 0)
    StackchanDesk.stackchan_desk_take(@tape, 2 * (@tape_length + @tape_at), bytes, FRAME_BYTES)
    @tape_at += bytes / 2
  end

  def answer(action)
    if action == StackchanBarge::DUCK
      StackchanDesk.stackchan_ear_port_duck(1)
    elsif action == StackchanBarge::RELEASE
      StackchanDesk.stackchan_ear_port_duck(0)
    elsif action == StackchanBarge::CUT
      @cuts += 1
      StackchanDesk.stackchan_ear_port_cut
      StackchanDesk.stackchan_ear_port_duck(0)
    end
  end

  def keep(flags)
    if @kept >= BLOCKS
      @lost += 1
      @gap = true
      return
    end
    at = ((@first + @kept) % BLOCKS) * BLOCK_BYTES
    @heard.set_value(:s16, at, @coder.predicted)
    @heard.set_value(:U8, at + 2, @coder.index)
    @heard.set_value(:U8, at + 3, flags | (@gap ? GAP : 0))
    @gap = false
    i = 0
    while i < BLOCK_SAMPLES / 2
      low = @coder.encode(@frame.get_value(:s16, 4 * i))
      @heard.set_value(:U8, at + 4 + i, low | (@coder.encode(@frame.get_value(:s16, 4 * i + 2)) << 4))
      i += 1
    end
    @kept += 1
  end
end
