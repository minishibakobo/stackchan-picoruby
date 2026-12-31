require 'prism'

module QemuGate
  QEMU_VERSION = 'esp_develop_9.2.2_20261109'
  QEMU_RELEASE_TAG = 'esp-develop-9.2.2-20261109'

  PINS = {
    'x86_64-linux' => {
      url: "https://github.com/espressif/qemu/releases/download/#{QEMU_RELEASE_TAG}/" \
           "qemu-xtensa-softmmu-#{QEMU_VERSION}-x86_64-linux-gnu.tar.xz",
      sha256: 'fbc3bffa9fa71192847969a627a584aabe2e86d85bed4902a096ff06c2b8a815',
    },
    'aarch64-linux' => {
      url: "https://github.com/espressif/qemu/releases/download/#{QEMU_RELEASE_TAG}/" \
           "qemu-xtensa-softmmu-#{QEMU_VERSION}-aarch64-linux-gnu.tar.xz",
      sha256: 'dad4a8f44b5649b1f110963d479a77edb0ad2484cde79403e3a19c50efdd5281',
    },
    'x86_64-darwin' => {
      url: "https://github.com/espressif/qemu/releases/download/#{QEMU_RELEASE_TAG}/" \
           "qemu-xtensa-softmmu-#{QEMU_VERSION}-x86_64-apple-darwin.tar.xz",
      sha256: 'f0d0e055fb4e190cc2c652f0591f74ea00e543acd7b88cde7e34d24f51f87d11',
    },
    'arm64-darwin' => {
      url: "https://github.com/espressif/qemu/releases/download/#{QEMU_RELEASE_TAG}/" \
           "qemu-xtensa-softmmu-#{QEMU_VERSION}-aarch64-apple-darwin.tar.xz",
      sha256: '35d0b68908c90697f997543e0c604d4462b46abff7c4bcb07ba513dcc300c792',
    },
  }.freeze

  FAIL_PATTERNS = [/Guru Meditation/, /abort\(\)/, /Rebooting\.\.\./, /assert failed/].freeze
  ERROR_CLASS_PATTERN = /\((?:[A-Z]\w*::)*[A-Z]\w*(?:Error|Exception)\)\s*$|^Error: |^Exception\(vm_id=/
  MARKER = 'QEMU_PROBE_OK'
  SHELL_PROMPT = '$> '

  Verdict = Struct.new(:pass, :message, :decided)
  FLASH_CONSOLE_DEFINE = "#define CONFIG_ESP_CONSOLE_USB_SERIAL_JTAG 1"

  BOOTS = 3
  TERMINAL_ANSWERS = { "\e[5n" => "\e[0n", "\e[6n" => "\e[24;80R" }.freeze

  module_function

  def terminal_answers(shown) = shown.scan(Regexp.union(TERMINAL_ANSWERS.keys)).map { |asked| TERMINAL_ANSWERS.fetch(asked) }

  def overall(verdicts)
    failed = verdicts.reject(&:pass)
    return failed.first unless failed.empty?
    Verdict.new(true, "#{verdicts.size} boots: #{verdicts.first.message}", true)
  end

  def platform(host_os:, host_cpu:)
    os = case host_os
         when /linux/ then 'linux'
         when /darwin/ then 'darwin'
         end
    cpu = case host_cpu
          when /x86_64|amd64/ then 'x86_64'
          when /aarch64|arm64/ then 'aarch64'
          end
    key = { ['linux', 'x86_64'] => 'x86_64-linux',
            ['linux', 'aarch64'] => 'aarch64-linux',
            ['darwin', 'x86_64'] => 'x86_64-darwin',
            ['darwin', 'aarch64'] => 'arm64-darwin' }[[os, cpu]]
    raise "unsupported platform: host_os=#{host_os.inspect} host_cpu=#{host_cpu.inspect}" unless key
    key
  end

  def efuse_image
    bytes = Array.new(1024, 0)
    bytes[37] = 0x0c
    bytes[64] = 0x01
    bytes.pack('C*')
  end

  def argv(qemu:, flash:, efuse:)
    [
      qemu,
      '-M', 'esp32s3',
      '-m', '8M',
      '-drive', "file=#{flash},if=mtd,format=raw",
      '-drive', "file=#{efuse},if=none,format=raw,id=efuse",
      '-global', 'driver=nvram.esp32s3.efuse,property=drive,value=efuse',
      '-global', 'driver=timer.esp32s3.timg,property=wdt_disable,value=true',
      '-display', 'none',
      '-serial', 'stdio',
      '-monitor', 'none',
    ]
  end

  def sdkconfig_defaults(cores3_list, fragment_path)
    cores3_list.split(';').map { |entry| entry == 'sdkconfigs/usb_console' ? fragment_path : entry }.join(';')
  end

  def top_level_requires(path)
    result = Prism.parse(File.read(path))
    raise "parse error: #{result.errors}" unless result.success?

    result.value.statements.body.each_with_object([]) do |node, out|
      next unless node.is_a?(Prism::CallNode)
      next unless node.name == :require && node.receiver.nil?

      args = node.arguments&.arguments
      next unless args && args.size == 1 && args.first.is_a?(Prism::StringNode)

      out << "require '#{args.first.unescaped}'"
    end
  end

  def probe_source(application:, gem_sources:, version:)
    sections = []
    sections << top_level_requires(application).join("\n")
    sections << version
    gem_sources.each { |path| sections << File.read(path) }
    sections << "class StackChan::Robot\n  def run\n  end\nend"
    sections << File.read(application)
    sections << <<~RUBY
      puts "version \#{StackChan::VERSION} \#{StackChan::COMMIT}"
      sound = StackChan::Robot::Voice.new
      raise "a sound plays before any was asked for" if sound.busy?
      puts "sound level=\#{sound.level} voice=\#{sound.report} stream=\#{sound.stream_report}"
    RUBY
    sections << <<~RUBY
      raise "a picture that stays the same moves" unless StackchanAot.motion("\\x40" * 1200, "\\x40" * 1200, 8) == 0
      puts "camera \#{StackchanCamera.report}"
      packet = SduStreams.stream(7, MOQT.subgroup(2, 0x7FFFFFFF, 1, "picture"), true)
      objects = MOQT::Subgroup.new(64).feed(SduStreams.unpack(packet)[2])
      raise "an object came back as \#{objects}" unless objects == [[2, 0x7FFFFFFF, 0, 1, 0, "picture"]]
      puts "live \#{StackchanLive.report}"
      raise "the microphone did not open" unless StackchanEar.open(0) && StackchanEar.start
      puts "ear \#{StackchanEar.report}"
      StackchanEar.stop
    RUBY
    sections << <<~RUBY
      echo = StackchanAec.rehearse
      puts "echo \#{echo}"
      raise "no echo canceller: \#{echo}" unless echo.start_with?("internal:")
    RUBY
    sections << <<~RUBY
      deepest = StackchanBoard.stack_free
      late = 2_147_483_647
      3000.times do |i|
        late += 1000
        raise "wrong" unless late / 1000 - 2_147_483 == i + 1
      end
      deeper = deepest - StackchanBoard.stack_free
      puts "bigint stack \#{deeper} of \#{deepest}"
      raise "an Integer past 32 bits takes \#{deeper} bytes of stack" if deeper > 128
    RUBY
    sections << 'puts "QEMU_PROBE_OK"'
    sections.join("\n\n")
  end

  def verdict(log)
    text = log.to_s
    marker_at = text.index(MARKER)
    prompt_at = marker_at && text.index(SHELL_PROMPT, marker_at)
    text = text[0, prompt_at + SHELL_PROMPT.size] if prompt_at
    FAIL_PATTERNS.each do |pattern|
      match = text[pattern]
      return Verdict.new(false, "boot log shows #{match.inspect}", true) if match
    end

    text.each_line do |line|
      return Verdict.new(false, "boot log shows #{line.strip.inspect}", true) if line.match?(ERROR_CLASS_PATTERN)
    end

    return Verdict.new(false, 'no marker', false) unless marker_at
    return Verdict.new(true, "marker #{MARKER} found and the shell prompt followed", true) if prompt_at

    Verdict.new(false, "marker #{MARKER} found but no shell prompt after it", false)
  end

  def flash_console_ok?(sdkconfig_h)
    sdkconfig_h.to_s.include?(FLASH_CONSOLE_DEFINE)
  end
end
