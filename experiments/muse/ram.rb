# The RAM check.rb saw, side by side: ruby ram.rb <build dir>...
require "json"

ARGV.each do |build|
  rams = JSON.parse(File.read("#{build}/ram.json"))
  puts File.basename(build)
  rams.each do |name, answer|
    ram = answer["ram"]
    vm = answer["vm"]
    line = format("  %-18s internal free=%d least=%d largest=%d", name, ram["free"], ram["least"], ram["largest"])
    line << format("  psram free=%d", ram["psram_free"]) if ram["psram_free"].positive?
    line << format("  VM used=%d of %d", vm["used"], vm["total"]) if vm
    puts line
    puts "    #{answer["session"].map { |key, value| "#{key}=#{value}" }.join(" ")}" if answer["session"]
  end
  puts "  stack left: #{rams.values.last["stacks"].map { |task, left| "#{task}=#{left}" }.join(" ")}"
end
