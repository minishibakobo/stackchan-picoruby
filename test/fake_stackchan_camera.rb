module StackchanCamera
  def self.reset
    @state = :off
    @calls = []
    @thumbnail = nil
    @jpeg = ""
    @developed = ""
    @accepts = true
  end

  def self.refuse
    @accepts = false
  end

  def self.calls = @calls
  def self.state = @state

  def self.state=(state)
    @state = state
  end

  def self.thumbnail = @thumbnail

  def self.thumbnail=(picture)
    @thumbnail = picture
  end

  def self.develops(jpeg)
    @developed = jpeg
  end

  def self.start(interval_ms = 200)
    @calls << [:start, interval_ms]
    return false unless @accepts
    @state = :starting if @state == :off || @state == :failed
    true
  end

  def self.stop
    @calls << [:stop]
    @state = :stopping
    @jpeg = ""
    nil
  end

  def self.shoot(quality)
    @calls << [:shoot, quality]
    @jpeg = @developed
    true
  end

  def self.jpeg_size = @jpeg.bytesize
  def self.jpeg_part(at, size) = @jpeg.byteslice(at, size) || ""
  def self.report = "#{@state},error:none"

  reset
end
