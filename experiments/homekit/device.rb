require "io/console"
require "open3"
require "timeout"
require_relative "board"

class Device
  SERVICE = "PicoRuby"
  SET_LINES = 0x8004746c
  CLEAR_LINES = 0x8004746b
  DTR = [2].pack("i")
  RTS = [4].pack("i")

  def initialize(build)
    @build = build
  end

  def boot(fresh: true)
    stop
    @port ||= Board.find
    @file = File.open("#{@build}/device.log", "wb")
    @reader = Thread.new { read_forever }
    @reader.report_on_exception = false
    Timeout.timeout(20) { sleep 0.05 until @serial }
    reset
  end

  def stop
    @reader&.kill&.join
    @serial&.close
    @file&.close
    @reader = @serial = @file = nil
  end

  def send_line(line)
    @serial.write("#{line}\n")
    @serial.flush
  end

  def log = File.binread("#{@build}/device.log").gsub("\r\n", "\n")

  def report = log.scan(/^.*\[(?:HEAP|STACK)\].*\n/).join

  def online? = log.include?("[WIFI] joined")

  def host = service[:host]

  def port = service[:port]

  def announced?(flag) = service[:sf] == flag.to_s

  private

  def service
    text = +""
    Open3.popen2e("/usr/bin/dns-sd", "-L", SERVICE, "_hap._tcp", "local") do |_, output, process|
      deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 3
      while (left = deadline - Process.clock_gettime(Process::CLOCK_MONOTONIC)) > 0
        text << output.readpartial(4096) if output.wait_readable(left)
      end
      Process.kill("TERM", process.pid)
    end
    at = text.scan(/can be reached at (\S+?)\.?:(\d+)/).last or return {}
    { host: at[0], port: Integer(at[1]), sf: text.scan(/\bsf=(\d)/).last&.first }
  end

  def reset
    @serial.ioctl(CLEAR_LINES, DTR)
    @serial.ioctl(SET_LINES, RTS)
    sleep 0.1
    @serial.ioctl(CLEAR_LINES, RTS)
  end

  def read_forever
    loop do
      @serial = File.open(@port, File::RDWR | File::NOCTTY | File::NONBLOCK).tap(&:raw!)
      loop do
        @serial.wait_readable
        @file.write(@serial.readpartial(4096))
        @file.flush
      end
    rescue EOFError, SystemCallError
      sleep 0.1
    end
  end
end
