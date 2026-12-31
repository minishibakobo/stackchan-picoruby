# Boots a build of build.sh under ESP-IDF 6.0.3's QEMU: ruby qemu.rb <build dir> [seconds]
# UART0 is the firmware's console (<build dir>/qemu.log), UART1 a Unix socket (<build dir>/bench.sock) for check.rb.
require "json"
require "pathname"
require "socket"

FLASH_SIZE = 8 * 1024 * 1024
TOOLS = ENV["IDF_TOOLS_PATH"] || File.expand_path("~/.espressif-6.0.3")
QEMU = ENV["QEMU"] || Dir["#{TOOLS}/tools/qemu-xtensa/*/qemu/bin/qemu-system-xtensa"].max ||
       abort("QEMU=<path of qemu-system-xtensa>")

def bench_socket(build) = Pathname("#{build}/bench.sock").relative_path_from(Dir.pwd).to_s

def merged_flash(build)
  flash = "\xFF".b * FLASH_SIZE
  JSON.parse(File.read("#{build}/flasher_args.json"))["flash_files"].each do |offset, file|
    image = File.binread(File.expand_path(file, build))
    flash[Integer(offset), image.bytesize] = image
  end
  raise "the images do not fit in the flash" if flash.bytesize != FLASH_SIZE
  File.binwrite("#{build}/qemu_flash.bin", flash)
end

# An ESP32-S3 revision v0.3, as ESP-IDF's tools/idf_py_actions/qemu_ext.py makes it.
def efuse
  bytes = Array.new(1024, 0)
  bytes[38] = 0x0c
  bytes.pack("C*")
end

def boot(build, seconds: nil)
  config = File.read("#{build}/sdkconfig")
  octal = config.match?(/^CONFIG_SPIRAM_MODE_OCT=y/)
  psram = config.match?(/^CONFIG_SPIRAM=y/) ? ["-m", "8M", "-global", "driver=ssi_psram,property=is_octal,value=#{octal}"] : []
  merged_flash(build)
  File.binwrite("#{build}/qemu_efuse.bin", efuse)
  socket = bench_socket(build)
  File.delete(socket) if File.exist?(socket)
  argv = [QEMU, "-M", "esp32s3", *psram,
          "-drive", "file=#{build}/qemu_flash.bin,if=mtd,format=raw",
          "-drive", "file=#{build}/qemu_efuse.bin,if=none,format=raw,id=efuse",
          "-global", "driver=nvram.esp32s3.efuse,property=drive,value=efuse",
          "-global", "driver=timer.esp32s3.timg,property=wdt_disable,value=true",
          "-nic", "user,model=open_eth", "-display", "none", "-monitor", "none",
          "-serial", "file:#{build}/qemu.log", "-serial", "unix:#{socket},server=on,wait=off"]
  File.write("#{build}/qemu.log", "")
  pid = Process.spawn(*argv, in: File::NULL, %i[out err] => "#{build}/qemu.err")
  return pid unless seconds
  sleep seconds
  stop(pid)
end

def stop(pid)
  Process.kill("TERM", pid)
  Process.wait(pid)
end

boot(File.expand_path(ARGV.fetch(0)), seconds: Integer(ARGV.fetch(1, "20"))) if $PROGRAM_NAME == __FILE__
