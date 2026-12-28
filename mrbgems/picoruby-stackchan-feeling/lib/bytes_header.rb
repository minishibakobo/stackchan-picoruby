require 'fileutils'

module BytesHeader
  def self.write(from, name, to)
    rows = File.binread(from).unpack('C*').each_slice(24).map { |row| row.join(',') }
    FileUtils.mkdir_p(File.dirname(to))
    File.write(to, "static const unsigned char #{name}[] = {\n#{rows.join(",\n")}\n};\n")
  end
end
