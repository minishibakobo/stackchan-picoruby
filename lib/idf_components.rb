require "fileutils"

module IdfComponents
  VM = "picoruby-esp32"
  OWN = %w[board camera sound].freeze

  module_function

  def list(root, r2p2, picoruby, build_config)
    [File.join(r2p2, "main"), *OWN.map { |part| File.join(root, "mrbgems/picoruby-stackchan-#{part}/idf") },
     vm(File.join(root, "build", "idf", VM), File.join(r2p2, "components", VM), picoruby, build_config)]
  end

  def vm(dir, upstream, picoruby, build_config)
    entries = Dir.children(upstream) - %w[build_config mrb]
    links = entries.to_h { |name| [name, File.join(upstream, name)] }
    links["picoruby"] = picoruby
    links["build_config/xtensa-esp-picoruby.rb"] = build_config
    FileUtils.mkdir_p(File.join(dir, "build_config"))
    (Dir.glob("{*,build_config/*}", File::FNM_DOTMATCH, base: dir).select { |name| File.symlink?(File.join(dir, name)) } - links.keys).each { |name| File.delete(File.join(dir, name)) }
    links.each do |name, target|
      link = File.join(dir, name)
      next if File.symlink?(link) && File.readlink(link) == target
      FileUtils.rm_f(link, verbose: false)
      File.symlink(target, link)
    end
    dir
  end
end
