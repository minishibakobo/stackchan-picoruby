require "open3"

module Board
  PYTHON = Dir[File.expand_path("~/.espressif/python_env/idf5.5_*/bin/python")].max
  ROBOT_SERIAL = ENV["STACKCHAN_USB_SERIAL_FILE"] || File.expand_path("~/dev/src/github.com/minishibakobo/stackchan-picoruby/.stackchan-usb-serial")

  module_function

  def ports
    tree, = Open3.capture2("ioreg", "-r", "-c", "IOUSBHostDevice", "-l", "-w0")
    serial = nil
    tree.each_line.with_object({}) do |line, found|
      serial = $1 if line =~ /"USB Serial Number" = "([^"]+)"/
      found[$1] = serial if line =~ /"IOCalloutDevice" = "([^"]+)"/ && serial
    end.select { |port, _| port.include?("usbmodem") }
  end

  def esptool(port, *arguments)
    output, status = Open3.capture2e(PYTHON, "-m", "esptool", "--chip", "auto", "--port", port, *arguments)
    [output, status.success?]
  end

  def in_use?(port)
    names = [port, port.sub("/dev/cu.", "/dev/tty.")]
    output, = Open3.capture2e("lsof", "-t", *names)
    output.match?(/^\d+$/)
  end

  def misfits(output)
    {
      "chip is an ESP32-S3" => /Chip is ESP32-S3|Chip type:\s+ESP32-S3/,
      "flash is in the chip, 8 MB" => /Embedded Flash 8MB/,
      "flash answers 8 MB" => /Detected flash size: 8MB/
    }.reject { |_, pattern| output.match?(pattern) }.keys +
      (output.match?(/PSRAM/) ? ["no PSRAM"] : [])
  end

  def find
    robot = File.exist?(ROBOT_SERIAL) ? File.read(ROBOT_SERIAL).strip : nil
    candidates = ports.reject { |_, serial| robot && serial.casecmp?(robot) }.keys
    raise "#{candidates.size} candidate boards, want 1" unless candidates.size == 1
    port = candidates.first
    raise "#{port} is in use" if in_use?(port)
    output, ok = esptool(port, "--after", "no_reset", "flash_id")
    raise "esptool could not read #{port}" unless ok
    wrong = misfits(output)
    raise "#{port} is not the DualKey: #{wrong.join(", ")}" unless wrong.empty?
    port
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts "PASS DualKey (ESP32-S3, 8 MB flash in the chip, no PSRAM) on #{Board.find}"
  rescue => e
    abort "FAIL #{e.message}"
  end
end
