module StackchanVoice
  IDLE = 0
  WORKING = 1
  DONE = 2
  UNREAD = 3
  FAILED = 4

  @state = IDLE
  @said = []

  def self.said = @said
  def self.state = @state
  def self.state=(s)
    @state = s
  end

  def self.start(text)
    return false if @state == WORKING
    @said << text
    @state = WORKING
    true
  end

  def self.report = "state:#{@state}"
end
