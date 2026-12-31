module StackchanLive
  PSM = 0xD1
  IN_USE = 1
  BROKEN = 2

  def self.reset
    @number = nil
    @wants_sound = false
    @refusals = []
    @calls = []
    @accepts = true
  end

  def self.refuse
    @accepts = false
  end

  def self.calls = @calls

  def self.number=(number)
    @number = number
  end

  def self.number = @number

  def self.start(quality)
    @calls << [:start, quality]
    @accepts
  end

  def self.wants_sound=(wanted)
    @wants_sound = wanted
  end

  def self.wants_sound = @wants_sound
  def self.refusals = @refusals

  def self.refuse_sound(reason)
    @wants_sound = false
    @refusals << reason
    nil
  end

  def self.stop
    @wants_sound = false
    @calls << [:stop]
    nil
  end

  def self.report = "off,links:0"

  reset
end
