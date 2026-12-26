module StackchanStream
  RING = 32768

  def self.reset
    @playing = false
    @held = false
    @bytes = ""
    @played = []
    @taken = 0
    @drains = true
    @level = 0
    @stops = 0
    @cut = 0
  end

  def self.talk_over
    @cut = 1
    over
  end

  def self.played = @played
  def self.stops = @stops
  def self.playing? = @playing
  def self.level = @level
  def self.level=(n)
    @level = n
  end

  def self.hold
    @held = true
  end

  def self.release
    @held = false
    over if @finished
  end

  def self.stall
    @drains = false
  end

  def self.drain
    @taken = @bytes.bytesize
  end

  def self.over
    @played << @bytes if @playing
    @playing = false
  end

  def self.stop
    return false unless @playing
    @stops += 1
    over
    true
  end

  def self.open
    return false if @playing
    @playing = true
    @cut = 0
    @finished = false
    @bytes = ""
    @taken = 0
    true
  end

  def self.push(bytes)
    return -1 if !@playing || @finished
    drain if @drains
    room = RING - (@bytes.bytesize - @taken)
    return -1 if bytes.bytesize > room
    @bytes << bytes
    room - bytes.bytesize
  end

  def self.finish
    return false unless @playing
    @finished = true
    over unless @held
    true
  end

  def self.report = "#{@playing ? 'playing' : 'idle'},late:0,cut:#{@cut}"

  reset
end
