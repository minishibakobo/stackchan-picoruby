class StackchanStreamLogic
  RING          = 32_768
  AHEAD         = 4096
  REFILL        = 2048
  GONE_MS       = 5000
  BLOCK_SAMPLES = 128
  BLOCK_BYTES   = 64
  BLOCK_MS      = 16
  SILENT_BLOCKS = 14

  OVER    = 0
  SOUND   = 1
  SILENCE = 2

  WAITING  = 0
  PLAYING  = 1
  TRAILING = 2

  def initialize
    @ring = IO::Buffer.new(RING)
    @pcm = IO::Buffer.new(BLOCK_SAMPLES * 2)
    @coder = StackchanAdpcm.new
    @playing = false
    @finished = false
    @stopped = false
    @phase = WAITING
    @want = AHEAD
    @at = 0
    @kept = 0
    @seen = 0
    @quiet_ms = 0
    @silences = 0
    @trail = 0
    @late = 0
    @gone = 0
    @blocks = 0
    @cut = 0
  end

  def open
    return false if @playing
    @coder.reset
    @playing = true
    @finished = false
    @stopped = false
    @at = 0
    @kept = 0
    @trail = 0
    @late = 0
    @gone = 0
    @blocks = 0
    @cut = 0
    wait_for(AHEAD)
    true
  end

  def close(cut)
    @cut = cut ? 1 : 0
    @playing = false
  end

  def push(bytes)
    return -1 if !@playing || @finished || bytes > RING - @kept
    to = (@at + @kept) % RING
    first = bytes < RING - to ? bytes : RING - to
    StackchanDesk.stackchan_desk_take(@ring, to, first, 0)
    StackchanDesk.stackchan_desk_take(@ring, 0, bytes - first, first)
    @kept += bytes
    RING - @kept
  end

  def finish
    return false unless @playing
    @finished = true
  end

  def stop
    @stopped = true
    finish
  end

  def step
    if @phase == WAITING
      return SILENCE if still_waiting?
    end
    if @phase == PLAYING
      if @stopped || (@kept == 0 && @finished)
        @phase = TRAILING
      elsif @kept < BLOCK_BYTES && !@finished
        @late += 1
        wait_for(REFILL)
        return SILENCE if still_waiting?
        return step
      else
        play_block
        return SOUND
      end
    end
    return OVER if @trail == SILENT_BLOCKS
    @trail += 1
    SILENCE
  end

  def report
    "#{@playing ? 'playing' : 'idle'},late:#{@late},gone:#{@gone},played_ms:#{@blocks * BLOCK_MS},cut:#{@cut}"
  end

  private

  def wait_for(bytes)
    @phase = WAITING
    @want = bytes
    @seen = @kept
    @quiet_ms = 0
    @silences = 0
  end

  def still_waiting?
    if @silences > 0
      @quiet_ms += BLOCK_MS
      if @kept != @seen
        @seen = @kept
        @quiet_ms = 0
      end
      if @quiet_ms >= GONE_MS
        @gone = 1
        @phase = TRAILING
        return false
      end
    end
    if @kept >= @want || @finished
      @phase = PLAYING
      return false
    end
    @silences += 1
    true
  end

  def play_block
    take = @kept < BLOCK_BYTES ? @kept : BLOCK_BYTES
    i = 0
    while i < BLOCK_BYTES
      low = 0
      high = 0
      if i < take
        byte = @ring.get_value(:U8, (@at + i) % RING)
        low = @coder.decode(byte & 15)
        high = @coder.decode(byte >> 4)
      end
      @pcm.set_value(:s16, 4 * i, low)
      @pcm.set_value(:s16, 4 * i + 2, high)
      i += 1
    end
    @at = (@at + take) % RING
    @kept -= take
    @blocks += 1
    StackchanDesk.stackchan_desk_give(@pcm, 0, BLOCK_SAMPLES * 2, 0)
  end
end
