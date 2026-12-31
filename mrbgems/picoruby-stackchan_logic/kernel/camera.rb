class StackchanCameraLogic
  THUMB_WIDTH  = 40
  CELL         = 8
  LINE_BYTES   = 640
  BAND_BYTES   = LINE_BYTES * CELL
  JPEG_BYTES   = 65_536
  IN_PSRAM     = 16_640
  HALF_BYTES   = LINE_BYTES / 2

  REST     = 0
  CLOSE    = 1
  BRING_UP = 2
  LOOK     = 3

  STATES   = %w[off starting on shooting stopping failed]
  OFF      = 0
  STARTING = 1
  ON       = 2
  SHOOTING = 3
  STOPPING = 4
  FAILED   = 5

  NO_SHOT = -1

  attr_reader :interval, :up

  def initialize
    @band = IO::Buffer.new(IN_PSRAM)
    @line = IO::Buffer.new(THUMB_WIDTH)
    @interval = 200
    @on = false
    @busy = false
    @up = false
    @starts = 0
    @starting = 0
    @failed_start = 0
    @stops = 0
    @seen_stops = 0
    @looking = 0
    @asked = 0
    @asked_stops = 0
    @quality = 0
    @shot = 0
    @done = 0
    @photo_stops = 0
    @photo_size = 0
    @thumbs = 0
    @thumb_stops = 0
    @error = "none"
    @init_ms = 0
    @frames = 0
    @dropped = 0
    @frame_ms = 0
    @jpeg_ms = 0
    @jpeg_bytes = 0
    @stack_free = 0
  end

  def needs_start?(interval)
    @interval = interval
    !@on || @failed_start == @starts
  end

  def start
    @starts += 1
    @on = true
  end

  def refuse(error)
    @error = error
  end

  def stop
    return unless @on
    @on = false
    @stops += 1
  end

  def step
    if @stops != @seen_stops
      @looking = @stops
      return CLOSE
    end
    return REST if !@on || @failed_start == @starts
    unless @up
      @busy = true
      @error = "none"
      @starting = @starts
      return BRING_UP
    end
    @looking = @stops
    @shot = @asked != @done && @asked_stops == @stops ? @asked : 0
    LOOK
  end

  def closed
    @up = false
    @thumbs = 0
    @photo_size = 0
    @seen_stops = @looking
    @busy = false
  end

  def brought_up(failure, ms)
    @init_ms = ms
    if failure.empty?
      @up = true
      return
    end
    @error = failure
    @done = @asked
    @failed_start = @starting
    @busy = false
  end

  def dropped
    @dropped += 1
    shot_done(0, "frame") if @shot != 0
  end

  def slot = (@thumbs + 1) % 2

  def shrink
    StackchanDesk.stackchan_desk_take(@band, 0, BAND_BYTES, 0)
    column = 0
    while column < THUMB_WIDTH
      sum = 0
      y = 0
      while y < CELL
        at = y * LINE_BYTES + column * CELL * 2
        last = at + CELL * 2
        while at < last
          sum += @band.get_value(:U8, at)
          at += 2
        end
        y += 1
      end
      @line.set_value(:U8, column, sum / (CELL * CELL))
      column += 1
    end
  end

  def line
    StackchanDesk.stackchan_desk_give(@line, 0, THUMB_WIDTH, 0)
  end

  def halve
    StackchanDesk.stackchan_desk_take(@band, 0, LINE_BYTES * 2, 0)
    at = 0
    to = 0
    while to < HALF_BYTES
      under = at + LINE_BYTES
      @band.set_value(:U8, to, average(at, at + 2, under, under + 2))
      @band.set_value(:U8, to + 1, average(at + 1, at + 5, under + 1, under + 5))
      @band.set_value(:U8, to + 2, average(at + 4, at + 6, under + 4, under + 6))
      @band.set_value(:U8, to + 3, average(at + 3, at + 7, under + 3, under + 7))
      at += 8
      to += 4
    end
  end

  def half_line
    StackchanDesk.stackchan_desk_give(@band, 0, HALF_BYTES, 0)
  end

  def seen(ms)
    @thumb_stops = @looking
    @thumbs += 1
    @frame_ms = ms
    @frames += 1
    @shot == 0 ? NO_SHOT : @quality
  end

  def developed(size, ms)
    return true if @stops != @looking
    @jpeg_ms = ms
    @jpeg_bytes = size
    if size > 0 && size <= JPEG_BYTES
      shot_done(size, "none")
      return true
    end
    shot_done(0, size == 0 ? "jpeg" : "jpeg_too_big")
    false
  end

  def rested(stack_free)
    @stack_free = stack_free
  end

  def state
    return @busy ? STOPPING : OFF unless @on
    return FAILED if @failed_start == @starts
    return STARTING if !@up || @seen_stops != @stops
    pending? ? SHOOTING : ON
  end

  def thumbnail
    return NO_SHOT if !@on || @thumbs == 0 || @thumb_stops != @stops
    @thumbs % 2
  end

  def shoot(quality)
    return false if !@on || @failed_start == @starts || pending?
    @quality = quality
    @asked_stops = @stops
    @asked += 1
    true
  end

  def jpeg_size
    return 0 if !@on || @done != @asked || @photo_stops != @stops
    @photo_size
  end

  def report(internal_free, internal_least)
    "#{STATES[state]},error:#{@error[0, 40]},init_ms:#{@init_ms},frames:#{@frames},dropped:#{@dropped},frame_ms:#{@frame_ms}," \
      "jpeg_ms:#{@jpeg_ms},jpeg_bytes:#{@jpeg_bytes},stack_free:#{@stack_free},internal_free:#{internal_free}," \
      "internal_least:#{internal_least}"
  end

  private

  def average(a, b, c, d) = (@band.get_value(:U8, a) + @band.get_value(:U8, b) + @band.get_value(:U8, c) + @band.get_value(:U8, d)) / 4

  def pending? = @asked != @done && @asked_stops == @stops

  def shot_done(size, outcome)
    @photo_size = size
    @photo_stops = @looking
    @error = outcome
    @done = @shot
  end
end
