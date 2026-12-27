require "open3"

# Puts the static memory of a gem that spinel-mrbgem seals into PSRAM: ESP-IDF links every
# `.ext_ram.bss*` section there (CONFIG_SPIRAM_ALLOW_BSS_SEG_EXTERNAL_MEMORY). One spinel
# runtime holds about 18 KB, which the ESP32-S3's internal RAM has no room for.
module ExternalBss
  module_function

  def move(spec)
    tool = ->(name) { spec.build.cc.command.split.last.sub(/gcc\z/, name) }
    sealed = spec.objs.grep(/_sealed\.o\z/)
    raise "#{spec.name} has no sealed object" if sealed.empty?
    sealed.each do |object|
      Rake::Task[object].enhance do
        names = sections(tool.("objdump"), object)
        raise "#{object} has no .bss section" if names.empty?
        moves = names.map { |name| "--rename-section=#{name}=.ext_ram#{name}" }
        Rake::FileUtilsExt.sh(tool.("objcopy"), *moves, object, verbose: false)
      end
    end
  end

  def sections(objdump, object)
    out, status = Open3.capture2e(objdump, "-h", object)
    raise out unless status.success?
    out.scan(/^\s*\d+ (\.bss\S*)\s+(\h+)/).filter_map { |name, size| name if size.hex > 0 }.uniq
  end
end
