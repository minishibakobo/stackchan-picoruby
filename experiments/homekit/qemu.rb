# Boots a build of build_*.sh under QEMU: ruby qemu.rb <build dir> [seconds]
# The accessory's port 80 is on 127.0.0.1:HAP_PORT (default 18080), its network on <build dir>/qemu.pcap.
require "json"
require "fileutils"

FLASH_SIZE = 4 * 1024 * 1024
QEMU = ENV["QEMU"] || Dir[File.expand_path("../../build/qemu/*/qemu/bin/qemu-system-xtensa", __dir__)].max ||
       abort("QEMU=<path of qemu-system-xtensa>")

def merged_flash(build, psram: false)
  flash = "\xFF".b * FLASH_SIZE
  JSON.parse(File.read("#{build}/flasher_args.json"))["flash_files"].each do |offset, file|
    image = File.binread("#{build}/#{file}")
    flash[Integer(offset), image.bytesize] = image
  end
  raise "the images do not fit in the flash" if flash.bytesize != FLASH_SIZE
  File.binwrite("#{build}/qemu_flash.bin", flash)
end

EFUSES = {
  "esp32s3" => -> { b = Array.new(1024, 0); b[37] = 0x0c; b[64] = 0x01; b.pack("C*") },
  "esp32" => -> { b = Array.new(124, 0); b[13] = 0x80; b[22] = 0x10; b.pack("C*") }
}.freeze

def machine(chip, build)
  common = ["-drive", "file=#{build}/qemu_flash.bin,if=mtd,format=raw",
            "-drive", "file=#{build}/qemu_efuse.bin,if=none,format=raw,id=efuse",
            "-global", "driver=nvram.#{chip}.efuse,property=drive,value=efuse",
            "-global", "driver=timer.#{chip}.timg,property=wdt_disable,value=true"]
  case chip
  when "esp32s3" then ["-M", chip, "-m", "8M", *common, "-global", "driver=ssi_psram,property=is_octal,value=true"]
  when "esp32" then ["-M", chip, "-m", "4M", *common, "-global", "driver=esp32.gpio,property=strap_mode,value=0x0f"]
  else abort "no machine for #{chip}"
  end
end

def boot(build, seconds: nil, fresh: true)
  chip = File.read("#{build}/sdkconfig")[/^CONFIG_IDF_TARGET="(\w+)"/, 1]
  merged_flash(build) if fresh
  File.binwrite("#{build}/qemu_efuse.bin", EFUSES.fetch(chip).call)
  port = ENV.fetch("HAP_PORT", "18080")
  argv = [QEMU, *machine(chip, build), "-display", "none", "-monitor", "none", "-serial", "stdio", "-serial", "file:#{build}/heap.log",
          "-nic", "user,id=net,model=open_eth,hostfwd=tcp:127.0.0.1:#{port}-:80",
          "-object", "filter-dump,id=dump,netdev=net,file=#{build}/qemu.pcap"]
  keyboard, @terminal = IO.pipe
  pid = Process.spawn(*argv, in: keyboard, %i[out err] => "#{build}/qemu.log")
  return pid unless seconds
  sleep seconds
  stop(pid)
end

def stop(pid)
  Process.kill("TERM", pid)
  Process.wait(pid)
end

if $PROGRAM_NAME == __FILE__
  boot(File.expand_path(ARGV.fetch(0)), seconds: Integer(ARGV.fetch(1, "20")))
end
