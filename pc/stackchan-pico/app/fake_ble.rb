class FakeBleClient
  attr_reader :last_detail_frame

  def robot_version = StackChan::VERSION
  def robot_commit = "fake"

  def initialize
    @last_detail_frame = nil
    @connected         = false
  end

  def connect
    @connected = true
    self
  end

  def connected?
    @connected
  end

  def lost?
    false
  end

  def drain
    self
  end

  def reset_link
    @connected = false
  end

  def keepalive
    raise StackChan::Controller::ConnectionError, "not connected" unless @connected
    $stderr.write("[fake_ble] remote touches []\n"); $stderr.flush
    []
  end

  def send
    raise StackChan::Controller::ConnectionError, "not connected" unless @connected
    b = StackChan::Controller::SendBuilder.new
    yield b
    b.to_frames.each { |f| write_frame(f) }
    self
  end

  def call_front(msg, args)
    raise StackChan::Controller::ConnectionError, "not connected" unless @connected
    $stderr.write("[fake_ble] remote #{msg} #{args.inspect}\n"); $stderr.flush
    ["<#{msg}:fake>\n"]
  end

  private

  def write_frame(frame)
    $stderr.write("[fake_ble] write_frame #{frame.inspect}\n"); $stderr.flush
    @last_detail_frame =
      if frame.key?("read")
        "<yaw_raw:0,pitch_raw:0>\n"
      elsif frame.key?("YL") || frame.key?("YR") || frame.key?("PU")
        "<YL_actual:0,PU_actual:0>\n"
      else
        nil
      end
  end
end
