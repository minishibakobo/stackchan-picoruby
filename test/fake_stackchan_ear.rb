module StackchanEar
  def self.reset
    @opened = []
    @listening = false
    @for_live = false
    @settings = {}
    @blocks = ""
    @tape = ""
    @recorded = []
    @probes = 0
    @accepts = true
  end

  def self.opened = @opened
  def self.settings = @settings
  def self.recorded = @recorded
  def self.probes = @probes
  def self.listening? = @listening
  def self.for_live? = @for_live

  def self.refuse
    @accepts = false
  end

  def self.hears(blocks)
    @blocks << blocks
  end

  def self.tape=(bytes)
    @tape = bytes
  end

  def self.open(mclk)
    @opened << mclk
    @accepts
  end

  def self.start(for_live = false)
    return false unless @accepts
    @for_live = for_live
    @listening = true
  end

  def self.stop
    @listening = false
    @blocks = ""
    nil
  end

  def self.read(room)
    part = @blocks.byteslice(0, room).to_s
    @blocks = @blocks.byteslice(part.bytesize, @blocks.bytesize).to_s
    part
  end

  def self.set(name, value)
    return false unless %w[aec barge delay over_noise over_echo leak].include?(name)
    @settings[name] = value
    true
  end

  def self.record(samples)
    @recorded << samples
    @listening
  end

  def self.tape(at, room) = @tape.byteslice(at, room).to_s

  def self.probe
    @probes += 1
    @listening
  end

  def self.report = "#{@listening ? 'on' : 'off'},aec:0"

  reset
end
