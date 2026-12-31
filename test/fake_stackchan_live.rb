module StackchanLive
  PSM = 0xD1

  def self.reset
    @number = nil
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

  def self.stop
    @calls << [:stop]
    nil
  end

  def self.report = "off,links:0"

  reset
end
