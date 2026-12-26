module StackchanVoice
  IDLE = 0
  WORKING = 1
  DONE = 2
  UNREAD = 3
  FAILED = 4

  def self.reset
    @state = IDLE
    @said = []
    @loudness = []
    @result = WORKING
  end

  def self.said = @said
  def self.loudness = @loudness
  def self.state = @state
  def self.state=(s)
    @state = s
  end

  def self.result=(s)
    @result = s
  end

  def self.start(text, permille)
    return false if @state == WORKING
    @said << text
    @loudness << permille
    @state = @result
    true
  end

  def self.report = "#{%w[idle working done unread failed][@state]},error:"

  reset
end
