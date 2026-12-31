require "json"
require_relative "board"

build = File.expand_path(ARGV.fetch(0))
erase = ARGV[1] == "--erase"
begin
  settings = File.read("#{build}/sdkconfig")
  raise "#{build} is not a build for the DualKey" unless settings.include?('CONFIG_PARTITION_TABLE_CUSTOM_FILENAME="partitions.dualkey.csv"') &&
                                                         settings.include?("CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG=y")
  arguments = JSON.parse(File.read("#{build}/flasher_args.json"))
  port = Board.find
  options = arguments["write_flash_args"]
  files = arguments["flash_files"].flat_map { |offset, file| [offset, "#{build}/#{file}"] }
  output, ok = Board.esptool(port, "--baud", "460800", "write_flash", *("--erase-all" if erase), *options, *files)
  File.write("#{build}/flash.log", output)
  hashes = output.scan("Hash of data verified").size
  raise "esptool failed, see #{build}/flash.log" unless ok && hashes == arguments["flash_files"].size
  puts "PASS wrote and verified #{hashes} images"
rescue => e
  abort "FAIL #{e.message}"
end
