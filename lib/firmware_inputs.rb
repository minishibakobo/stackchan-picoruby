require "digest"
require "open3"

module FirmwareInputs
  PATHS = %w[build_config/esp32-stackchan.rb .ruby-version aot/kernels aot/multicore.pin aot/spinel-mrbgem.pin aot/c-mrbgem.pin
             lib/aot_kernels.rb lib/external_bss.rb tools/aot mrbgems/picoruby-stackchan_logic mrbgems/picoruby-stackchan-sound
             mrbgems/picoruby-stackchan-camera mrbgems/picoruby-stackchan-live mrbgems/picoruby-moqt mrbgems/picoruby-sdu-streams mrbgems/picoruby-stackchan-board build_config/partitions.csv
             build_config/cores3.sdkconfig build_config/nimble.sdkconfig build_config/camera.sdkconfig build_config/memory.sdkconfig].freeze

  module_function

  def digest(root, trees:, extra: [])
    of_files = PATHS.flat_map { |path| files(File.join(root, path)) }.map { |file| [file.delete_prefix(root), Digest::SHA256.file(file).hexdigest] }
    of_trees = trees.sort.map { |dir| [dir, git(dir, "rev-parse", "HEAD"), git(dir, "diff", "HEAD", "--submodule=diff")] }
    Digest::SHA256.hexdigest([of_files, of_trees, extra].inspect)
  end

  def files(path) = File.directory?(path) ? Dir[File.join(path, "**", "*")].select { |f| File.file?(f) }.sort : [path]

  def git(dir, *args)
    out, status = Open3.capture2("git", "-C", dir, *args)
    raise "git #{args.join(' ')} failed in #{dir}" unless status.success?
    out
  end
end
