require "json"
require "fileutils"

class Qemu
  PATH = ENV["QEMU"] || Dir[File.expand_path("../../build/qemu/*/qemu/bin/qemu-system-xtensa", __dir__)].max ||
         abort("QEMU=<path of qemu-system-xtensa>")
  EFUSES = {
    "esp32s3" => -> { b = Array.new(1024, 0); b[37] = 0x0c; b[64] = 0x01; b.pack("C*") },
    "esp32" => -> { b = Array.new(124, 0); b[13] = 0x80; b[22] = 0x10; b.pack("C*") }
  }.freeze

  attr_reader :host, :port

  def initialize(build)
    @build = build
    @host = "127.0.0.1"
    @port = Integer(ENV.fetch("HAP_PORT", "18080"))
    File.write("#{build}/heap.log", "")
  end

  def boot(fresh: true)
    stop
    chip = File.read("#{@build}/sdkconfig")[/^CONFIG_IDF_TARGET="(\w+)"/, 1]
    merge_flash if fresh
    File.binwrite("#{@build}/qemu_efuse.bin", EFUSES.fetch(chip).call)
    argv = [PATH, *machine(chip), "-display", "none", "-monitor", "none", "-serial", "stdio", "-serial", "file:#{@build}/heap.log",
            "-nic", "user,id=net,model=open_eth,hostfwd=tcp:#{@host}:#{@port}-:80",
            "-object", "filter-dump,id=dump,netdev=net,file=#{@build}/qemu.pcap"]
    keyboard, @terminal = IO.pipe
    @pid = Process.spawn(*argv, in: keyboard, %i[out err] => "#{@build}/qemu.log")
  end

  def stop
    return unless @pid
    Process.kill("TERM", @pid)
    Process.wait(@pid)
    @pid = nil
  end

  def log = File.binread("#{@build}/qemu.log")

  def report = File.binread("#{@build}/heap.log")

  def online? = log.include?("qemu_eth: IP")

  def announced?(flag) = File.binread("#{@build}/qemu.pcap").scan(/_hap.*?\bsf=(\d)\b/mn).last == [flag.to_s]

  private

  def merge_flash
    arguments = JSON.parse(File.read("#{@build}/flasher_args.json"))
    size = Integer(arguments["flash_settings"]["flash_size"].delete_suffix("MB")) * 1024 * 1024
    flash = "\xFF".b * size
    arguments["flash_files"].each do |offset, file|
      image = File.binread("#{@build}/#{file}")
      flash[Integer(offset), image.bytesize] = image
    end
    raise "the images do not fit in the flash" if flash.bytesize != size
    File.binwrite("#{@build}/qemu_flash.bin", flash)
  end

  def machine(chip)
    common = ["-drive", "file=#{@build}/qemu_flash.bin,if=mtd,format=raw",
              "-drive", "file=#{@build}/qemu_efuse.bin,if=none,format=raw,id=efuse",
              "-global", "driver=nvram.#{chip}.efuse,property=drive,value=efuse",
              "-global", "driver=timer.#{chip}.timg,property=wdt_disable,value=true"]
    case chip
    when "esp32s3" then ["-M", chip, "-m", "8M", *common, "-global", "driver=ssi_psram,property=is_octal,value=true"]
    when "esp32" then ["-M", chip, "-m", "4M", *common, "-global", "driver=esp32.gpio,property=strap_mode,value=0x0f"]
    else abort "no machine for #{chip}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  qemu = Qemu.new(File.expand_path(ARGV.fetch(0)))
  qemu.boot
  sleep Integer(ARGV.fetch(1, "20"))
  qemu.stop
end
