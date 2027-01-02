require "digest"
require "fileutils"
require "json"
require "open3"
require_relative "firmware_inputs"

class TestInputs
  RUNNER = %w[Gemfile Gemfile.lock .ruby-version Rakefile bin/picorake lib/build_paths.rb lib/firmware_inputs.rb lib/job_pool.rb lib/test_inputs.rb
              tools/tasks.rb tools/test.rb test/picotest/harness.rb test/picotest/suites.rb].freeze
  BROAD = {
    "rigor" => %w[{check,apps,lib,mrbgems,pc,test,test-host}/**/*.rb mrbgems/*/sig/*.rbs .rigor.dist.yml rigor.baseline.json tools/rigor.rb tools/one_at_a_time.rb],
    "host source_rules_test.rb" => %w[**/*],
    "host check_sheet_test.rb" => %w[**/*],
  }.freeze
  ONLY_BROAD = %w[**/*.md LICENSE .mcp.json .rigor.dist.yml rigor.baseline.json tools/rigor.rb mrbgems/*/sig/*.rbs check/results/*
                  test-host/source_rules_test.rb apps/{ios,watchos}/Sources/*.swift apps/{ios,watchos}/project.yml pc/transcribe/*.swift].freeze
  FIRMWARE = FirmwareInputs::PATHS.flat_map { |path| [path, "#{path}/**/*"] }.freeze
  LOGIC = %w[test-host/logic_library.rb lib/aot_kernels.rb tools/aot/setup.sh tools/one_at_a_time.rb aot/*.pin mrbgems/picoruby-stackchan_logic/**/*].freeze
  KERNELS = "mrbgems/picoruby-stackchan_logic/kernel/*.rb"
  DEVICE_GEMS = "mrbgems/picoruby-{stackchan-led,si12t,ft6336,es7210,aw88298,drb-ble,stackchan-robot}/mrblib/**/*.rb"
  DEVICE_TOOLS = %w[tools/device.rb tools/one_at_a_time.rb VERSION lib/{idf_components,qemu_gate,esp_port,device_lock,version}.rb lib/deploy/*.rb].freeze
  ROBOT_APP = "apps/robot/app.rb"
  SOUND = "mrbgems/picoruby-stackchan-sound/**/*"
  CONTROLLER = "mrbgems/picoruby-stackchan-controller/mrblib/**/*.rb"
  MAC = ["VERSION", "pc/stackchan-pico/app/*.rb", "apps/mac/app.rb", "mrbgems/picoruby-drb-ble/mrblib/*.rb", CONTROLLER].freeze
  READS = {
    "qemu_check" => [*FIRMWARE, *DEVICE_TOOLS, ROBOT_APP, DEVICE_GEMS, "mrbgems/*/mrbgem.rake", "build_config/qemu_console.sdkconfig", "tools/picoruby_build.sh"],
    "theorems" => ["theorems/**/*", "tools/theorems.rb", "mrbgems/picoruby-stackchan_logic/kernel/*.rb", CONTROLLER,
                   "mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot/*.rb", "apps/*/app.rb"],
    "host c_mutants_test.rb" => %w[lib/c_mutants.rb],
    "host check_ops_test.rb" => %w[check/ops.rb check/stop.rb lib/device_lock.rb],
    "host check_runner_test.rb" => [*FIRMWARE, ROBOT_APP, "check/*.rb", "check/definition.yml", "lib/{flash_identity,device_lock}.rb"],
    "host aot_kernels_test.rb" => %w[lib/aot_kernels.rb],
    "host app_requires_test.rb" => ["tools/device.rb", ROBOT_APP],
    "host apple_app_env_test.rb" => %w[tools/picoruby_build.sh VERSION],
    "host barge_test.rb" => %w[mrbgems/picoruby-stackchan_logic/kernel/*.rb],
    "host board_settings_test.rb" => %w[build_config/partitions.csv build_config/cores3.sdkconfig mrbgems/picoruby-stackchan-board/**/*],
    "host camera_test.rb" => [*LOGIC, "test-host/fixtures/camera_player.c", "mrbgems/picoruby-stackchan-camera/**/*"],
    "host cloud_prepare_test.rb" => %w[tools/pinned_tree.sh],
    "host pinned_tree_test.rb" => %w[tools/pinned_tree.sh tools/picoruby_latest.sh],
    "host daemon_exit_test.rb" => MAC,
    "host deps_guard_test.rb" => %w[tools/check_deps_pushed.sh tools/hooks/pre_push_guard.sh],
    "host device_guard_test.rb" => %w[tools/hooks/device_guard.sh test-host/needs_plutil.rb],
    "host device_lock_test.rb" => %w[lib/device_lock.rb],
    "host dma_clock_test.rb" => ["test-host/fixtures/dma_clock.c", SOUND],
    "host duplex_test.rb" => ["test-host/fixtures/duplex_line.c", SOUND],
    "host ear_test.rb" => [*LOGIC, "test-host/fixtures/ear_line.c", SOUND, CONTROLLER],
    "host esp_port_test.rb" => %w[lib/esp_port.rb],
    "host feeling_test.rb" => %w[test-host/fixtures/feeling_* mrbgems/picoruby-stackchan-feeling/**/*],
    "host flash_identity_test.rb" => %w[lib/flash_identity.rb test-host/fixtures/cores3_*],
    "host idf_components_test.rb" => %w[lib/idf_components.rb mrbgems/picoruby-stackchan-*/idf/**/*],
    "host kernel_adpcm_test.rb" => [KERNELS, CONTROLLER],
    "host kernel_barge_test.rb" => [KERNELS],
    "host kernel_camera_test.rb" => [KERNELS, "test-host/desk.rb"],
    "host kernel_ear_test.rb" => [KERNELS, "test-host/desk.rb", CONTROLLER],
    "host kernel_stream_test.rb" => [KERNELS, "test-host/desk.rb", CONTROLLER],
    "host launch_agent_test.rb" => %w[lib/launch_agent.rb test-host/needs_plutil.rb],
    "host mac_boot_test.rb" => MAC,
    "host no_device_regexp_test.rb" => ["tools/device.rb", "build_config/esp32-stackchan.rb", ROBOT_APP, "mrbgems/*/mrblib/**/*.rb"],
    "host pc_lifecycle_test.rb" => %w[lib/pc_lifecycle.rb lib/launch_agent.rb test-host/needs_plutil.rb],
    "host one_at_a_time_test.rb" => %w[tools/one_at_a_time.rb],
    "host picoruby_build_test.rb" => %w[tools/picoruby_build.sh],
    "host pinned_file_test.rb" => [SOUND],
    "host qemu_gate_test.rb" => ["lib/qemu_gate.rb", "build_config/qemu_console.sdkconfig", ROBOT_APP, "mrbgems/**/mrbgem.rake", DEVICE_GEMS],
    "host r2p2_ref_test.rb" => %w[check/lock.yml tools/device.rb tools/pinned_tree.sh tools/picoruby_latest.sh tools/hooks/cloud_prepare.sh .github/workflows/deps.yml],
    "host rakefile_qemu_vm_test.rb" => ["tools/*.rb", "check/{sheet.rb,definition.yml}", *DEVICE_TOOLS, DEVICE_GEMS],
    "host robot_mcp_test.rb" => ["lib/robot_mcp.rb", "lib/version.rb", "VERSION", "tools/pc.rb", *MAC],
    "host version_test.rb" => %w[VERSION lib/version.rb pc/stackchan-pico/StackchanPico-Info.plist apps/{ios,watchos}/project.yml],
    "host release_sync_test.rb" => %w[lib/release_sync.rb lib/version.rb check/{sheet.rb,definition.yml} README.md Rakefile tools/{device,pc}.rb mrbgems/picoruby-stackchan-controller/mrbgem.rake pc/stackchan-pico/app/boot_daemon.rb apps/{ios,watchos}/project.yml],
    "host voice_test.rb" => ["test-host/fixtures/voice_player.c", "test-host/fixtures/voice/*", SOUND],
    "host stackchan_wrapper_test.rb" => %w[pc/stackchan-pico/bin/stackchan],
    "host stream_test.rb" => [*LOGIC, "test-host/fixtures/stream_player.c", SOUND, CONTROLLER],
    "host test_inputs_test.rb" => [],
    "device app_test.rb" => %w[spec/golden/*],
    "device face_golden_test.rb" => %w[spec/golden/*],
    "pc ios_app_test.rb" => %w[apps/ios/app.rb],
    "pc watchos_app_test.rb" => %w[apps/watchos/app.rb],
  }.freeze
  STARTS = "/the-check-starts-here"
  FLAGS = File::FNM_PATHNAME | File::FNM_DOTMATCH | File::FNM_EXTGLOB

  Choice = Struct.new(:runs, :changed, :unknown, :unproven)

  def initialize(root:, jobs:, outside:, store: File.join(root, "build", "test", "passed.json"))
    @root = root
    @store = store
    @outside = outside
    @files = tracked.to_h { |path| [path, state(File.join(root, path))] }
    @patterns = jobs.to_h { |job| [job.name, declared(job)] }
  end

  def unknown
    @unknown ||= begin
      known = [*@patterns.except(*BROAD.keys).values.compact.flatten, *RUNNER, *ONLY_BROAD]
      @files.keys.reject { |path| match?(known, path) }
    end
  end

  def read_by?(name, path)
    patterns = @patterns.fetch(name)
    patterns.nil? || match?(RUNNER, path) || match?(patterns, path) || unknown.include?(path)
  end

  def of(name)
    @of ||= {}
    @of[name] ||= { "outside" => @outside, "files" => @files.select { |path, _| read_by?(name, path) } }
  end

  def choose
    before = passed
    runs = @patterns.keys.reject { |name| before[name] == of(name) }
    changed = runs.flat_map { |name| differing(before[name], of(name)) }.tally
    unproven = runs.select { |name| before[name].nil? || before[name]["outside"] != @outside }
    Choice.new(runs, changed, changed.keys & unknown, unproven)
  end

  def undeclared(name, trace)
    seen = trace.each_line.drop_while { |line| !line.include?(STARTS) }.filter_map do |line|
      next if line.include?(" = -1 ")
      cwd, path = line.match(/\((?:AT_FDCWD<([^>]*)>, )?"([^"]*)"/)&.captures
      next unless path
      full = File.expand_path(path, cwd || @root)
      next unless full.start_with?("#{@root}/")
      relative = full.delete_prefix("#{@root}/")
      line.include?("O_DIRECTORY") ? "#{relative}/" : relative
    end
    seen.uniq.sort.reject { |path| path.end_with?("/") ? lists?(name, path) : !@files.key?(path) || read_by?(name, path) }
  end

  def record(names)
    FileUtils.mkdir_p(File.dirname(@store))
    File.open("#{@store}.lock", "w") do |lock|
      lock.flock(File::LOCK_EX)
      File.write("#{@store}.new", JSON.generate(passed.merge(names.to_h { |name| [name, of(name)] })))
      File.rename("#{@store}.new", @store)
    end
  end

  private

  def tracked
    out, status = Open3.capture2("git", "-c", "safe.directory=#{@root}", "-C", @root, "ls-files", "-z", "--cached", "--others", "--exclude-standard")
    raise "git lists no file of #{@root}" if !status.success? || out.empty?
    out.force_encoding("UTF-8").split("\0").uniq.sort.select { |path| File.file?(File.join(@root, path)) }
  end

  def state(file) = Digest::SHA256.file(file).hexdigest[0, 16] + (File.executable?(file) ? "x" : "")

  def declared(job)
    more = BROAD[job.name] || READS[job.name]
    return job.reads if more.nil?
    [*job.reads, *more, *(["test-host/#{job.name.split.last}"] if job.name.start_with?("host "))]
  end

  def lists?(name, dir)
    return true if @files.keys.none? { |path| path.start_with?(dir) }
    return true if name.start_with?("host ") && dir == "test-host/"
    @patterns.fetch(name).to_a.any? { |pattern| pattern.include?("*") && match?([File.join(File.dirname(pattern), "*")], "#{dir}new") }
  end

  def match?(patterns, path) = patterns.any? { |pattern| File.fnmatch?(pattern, path, FLAGS) }

  def passed
    JSON.parse(File.read(@store))
  rescue Errno::ENOENT, JSON::ParserError
    {}
  end

  def differing(before, now)
    return [] unless before
    (before["files"].to_a - now["files"].to_a | now["files"].to_a - before["files"].to_a).map(&:first).uniq
  end
end
