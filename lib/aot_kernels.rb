require "digest"
require "fileutils"
require "rbconfig"

module AotKernels
  LIB     = "stackchan_aot"
  ENTRIES = %w[StackchanAot.glyph16 StackchanAot.motion].freeze

  class Error < StandardError; end

  module_function

  def aot_dir(root) = File.join(root, "build", "aot")

  def spinel_mrbgem_dir(root) = File.join(aot_dir(root), "spinel-mrbgem")

  def c_mrbgem_dir(root) = File.join(aot_dir(root), "c-mrbgem")

  def multicore_dir(root) = File.join(aot_dir(root), "picoruby-multicore")

  def spinel(root) = File.join(aot_dir(root), "spinel", "bin", "spinel")

  def kernel(root) = File.join(aot_dir(root), "#{LIB}.rb")

  def env(root)
    { "SPINEL" => spinel(root), "SPINEL_MRBGEM_DIR" => spinel_mrbgem_dir(root), "C_MRBGEM_DIR" => c_mrbgem_dir(root) }
  end

  def build(root)
    tool = File.join(spinel_mrbgem_dir(root), "spinel-mrbgem.rb")
    raise Error, "run bin/picorake aot:setup first" unless File.file?(tool) && File.executable?(spinel(root))

    sources = Dir[File.join(root, "aot", "kernels", "*.rb")].sort
    raise Error, "no kernels in #{File.join(root, 'aot', 'kernels')}" if sources.empty?
    merged = sources.map { |f| File.read(f) }.join("\n")

    gems_dir = File.join(aot_dir(root), "gems")
    gem = File.join(gems_dir, "picoruby-#{LIB}")
    stamp = File.join(gems_dir, "#{LIB}.stamp")
    FileUtils.mkdir_p(gems_dir)
    File.write(kernel(root), merged) unless File.file?(kernel(root)) && File.read(kernel(root)) == merged

    inputs = [merged, *ENTRIES, File.read(File.join(root, "aot", "spinel-mrbgem.pin")),
              File.read(File.join(spinel_mrbgem_dir(root), "spinel.pin"))]
    want = Digest::SHA256.hexdigest(inputs.join("\0"))
    unless File.directory?(gem) && File.exist?(stamp) && File.read(stamp).strip == want
      FileUtils.rm_rf(gem)
      ok = system(env(root), RbConfig.ruby, tool, kernel(root), *ENTRIES, "-o", LIB, "-d", gems_dir)
      raise Error, "spinel-mrbgem could not write #{gem}" unless ok
      File.write(stamp, "#{want}\n")
    end
    gem
  end
end
