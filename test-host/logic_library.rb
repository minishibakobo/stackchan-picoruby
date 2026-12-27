require 'digest'
require 'etc'
require 'fileutils'
require 'open3'
require_relative '../lib/aot_kernels'

# The Ruby of picoruby-stackchan_logic, compiled by spinel for this machine, as a static
# library in build/test-host. It is built again when the kernel or a pin of it changes.
module LogicLibrary
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan_logic')
  KERNEL = File.join(GEM, 'kernel')
  DIR = File.join(ROOT, 'build/test-host/logic')
  CC = system('ccache', '--version', out: File::NULL) ? %w[ccache cc] : %w[cc]
  LIBRARY = File.join(DIR, 'liblogic.a')

  module_function

  def cc_args
    FileUtils.mkdir_p(File.dirname(DIR))
    File.open("#{DIR}.lock", "w") do |lock|
      lock.flock(File::LOCK_EX)
      build unless File.file?(LIBRARY) && File.read("#{LIBRARY}.stamp") == stamp
    end
    ["-I#{DIR}/gen/include", "-I#{GEM}/include", "-I#{AotKernels.multicore_dir(ROOT)}/include", "#{GEM}/src/stackchan_desk.c", LIBRARY, '-lm', '-lpthread']
  end

  def stamp
    sources = Dir[File.join(KERNEL, '*.rb')].sort + [File.join(ROOT, 'aot/spinel-mrbgem.pin'), File.join(ROOT, 'aot/multicore.pin'), __FILE__]
    Digest::SHA256.hexdigest(sources.map { |f| File.read(f) }.join("\0"))
  end

  def build
    run(File.join(ROOT, 'tools/aot/setup.sh'))
    FileUtils.rm_rf(DIR)
    FileUtils.mkdir_p(File.join(DIR, 'obj'))
    lib = File.join(AotKernels.spinel_mrbgem_dir(ROOT), 'lib')
    $LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
    require 'spinel_mrbgem'
    kernel = File.join(KERNEL, 'stackchan_logic.rb')
    entries = File.read(kernel).scan(/^  def self\.(\w+)/).map { |name,| "StackchanLogic.#{name}" }
    compiled = SpinelMrbgem::Spinel.new(bin: AotKernels.spinel(ROOT)).compile(kernel, entries, name: 'stackchan_logic', cc: 'cc')
    gen = File.join(DIR, 'gen')
    SpinelMrbgem::Mrbgem.generate(compiled, gen)
    defines, includes, flags = SpinelMrbgem::Mrbgem.compile_flags(compiled, gen)
    sources = Queue.new
    (Dir[File.join(gen, 'src/*.c')] - [File.join(gen, 'src/binding.c')]).each { |f| sources << f }
    sources.close
    Array.new(Etc.nprocessors) do
      Thread.new do
        while (source = sources.pop)
          run(*CC, '-std=gnu17', '-O2', '-w', *defines.map { |d| "-D#{d}" }, *includes.map { |i| "-I#{i}" }, *flags.flat_map(&:split),
              '-c', source, '-o', File.join(DIR, 'obj', "#{File.basename(source, '.c')}.o"))
        end
      end
    end.each(&:join)
    run('ar', 'rcs', LIBRARY, *Dir[File.join(DIR, 'obj/*.o')].sort)
    File.write("#{LIBRARY}.stamp", stamp)
  end

  def run(*cmd)
    out, status = Open3.capture2e(*cmd)
    raise "#{cmd.join(' ')}\n#{out}" unless status.success?
  end
end
