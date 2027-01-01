module Machine
  @offset_us = 0
  @delays = []
  def self.uptime_us = @offset_us
  def self.board_millis = @offset_us / 1000
  def self.delays = @delays
  def self.delay_ms(ms)
    @delays << ms
    @offset_us += ms * 1_000
  end
end

module ILI9342
  module Color
    WHITE = 0xFFFF
  end
end

module StackChan
  VERSION = "1.2.3"
  COMMIT  = "abc1234"
end
