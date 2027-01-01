require "drb"
require "mcp"
require "open3"
require "tmpdir"

class RobotMcp
  READINGS = { "voice" => "the last text it spoke", "stream" => "the last sound file", "hear" => "microphone and echo canceller", "camera" => "camera state and times",
               "screen" => "touch panel reads and taps", "pace" => "slowest round of its VM since last asked", "memory" => "its Ruby heap", "stack_free" => "stack left",
               "servo_health" => "errors of both servos" }.freeze
  FACES = %w[neutral smile joy surprised sad angry].freeze
  COLOURS = %w[red green blue yellow cyan magenta white off].freeze
  LOG_LINES = 100
  TOUCH_POLL_S = 0.2
  PERCENT = { type: "integer", minimum: 0, maximum: 100 }.freeze

  TOOLS = {
    status: ["Say whether the Mac's daemon holds the robot, and what it did last. Never connects.", {}, [], true],
    readings: ["Read one group of the robot's own measurements: #{READINGS.map { |name, what| "#{name} (#{what})" }.join(', ')}.", { name: { type: "string", enum: READINGS.keys } }, %w[name], true],
    log: ["Read the last lines of the daemon's log.", { lines: { type: "integer", minimum: 1, maximum: 500 } }, [], true],
    photo: ["Take a photo with the robot's camera and return it.", { quality: { type: "integer", minimum: 1, maximum: 100 } }, [], true],
    listen: ["Hear one utterance through the robot's microphone and return it as Japanese text. Ends after 15 s of silence.", {}, [], true],
    touches: ["Wait for touches of the head and the screen and return them.", { seconds: { type: "integer", minimum: 1, maximum: 60 } }, %w[seconds], true],
    selftest: ["Have the robot check its servos and return the pose it reads.", {}, [], false],
    face: ["Show a face.", { name: { type: "string", enum: FACES } }, %w[name], false],
    led: ["Light the LED ring.", { side: { type: "string", enum: %w[left right both] }, colour: { type: "string", enum: COLOURS }, mode: { type: "string", enum: %w[solid blink breathing off] } }, %w[side colour], false],
    head: ["Turn the head, in percent of its range. One of yaw_left and yaw_right. Needs torque on. Returns the pose when the order arrived.",
           { yaw_left: PERCENT, yaw_right: PERCENT, pitch_up: PERCENT, time_ms: { type: "integer", minimum: 0, maximum: 5000 } }, [], false],
    torque: ["Turn the servos' power on, or off so that the head can be moved by hand.", { on: { type: "boolean" } }, %w[on], false],
    say: ["Have the robot speak a Japanese text in its own voice, and wait until it ends.", { text: { type: "string", minLength: 1 } }, %w[text], false],
    play: ["Play a sound file of this Mac on the robot, and wait until it ends.", { path: { type: "string" }, title: { type: "string" } }, %w[path], false],
    stop: ["End the sound file that plays.", {}, [], false],
    volume: ["Set the robot's volume in dB until its next boot, or read it when db is left out.", { db: { type: "number", minimum: -96, maximum: 0 } }, [], false],
    watch: ["Keep the camera on so that the robot turns towards what moves, for some seconds; 0 ends it.", { seconds: { type: "integer", minimum: 0, maximum: 600 } }, %w[seconds], false],
  }.freeze

  class Hands
    def initialize(daemon, logdir:, to_wav:)
      @daemon = daemon
      @logdir = logdir
      @to_wav = to_wav
    end

    def status = @daemon.status.map { |key, value| "#{key}=#{value}" }.join(" ")
    def readings(name:) = out_of(@daemon.remote(name, [])).join.strip
    def listen = act("listen")
    def selftest = act("selftest")
    def face(name:) = act("face", name)
    def led(side:, colour:, mode: colour == "off" ? "off" : "solid") = act("led", side, colour, mode)
    def torque(on:) = act("torque", on ? "on" : "off")
    def say(text:) = act("tell", text)
    def stop = act("stop")
    def volume(db: nil) = act("amp_volume", *db)
    def watch(seconds:) = act("watch", seconds.zero? ? "off" : seconds)

    def head(time_ms: 500, **to)
      act("servo", *to.flat_map { |key, value| ["--#{key.to_s.tr('_', '-')}", value] }, "--time", time_ms)
    end

    def log(lines: LOG_LINES)
      File.foreach(File.join(@logdir, "daemon.log"), encoding: "UTF-8").each_with_object([]) { |line, last| last.push(line).size > lines && last.shift }.join
    end

    def photo(quality: 60)
      Dir.mktmpdir do |dir|
        path = File.join(dir, "photo.jpg")
        said = act("photo", path, quality)
        [said, { type: "image", data: [File.binread(path)].pack("m0"), mimeType: "image/jpeg" }]
      end
    end

    def play(path:, title: File.basename(path, ".*"))
      raise ArgumentError, "no file #{path}" unless File.file?(path)
      Dir.mktmpdir do |dir|
        wav = File.join(dir, "sound.wav")
        @to_wav.call(path, wav)
        act("play", wav, title)
      end
    end

    def touches(seconds:)
      act("connect")
      seen = []
      (seconds / TOUCH_POLL_S).round.times do
        event = @daemon.poll_touch
        break seen << "released" if event && event[:released]
        event ? seen << (event[:tap] ? "tap x=#{event[:tap][0]} y=#{event[:tap][1]}" : "head #{event[:name]}") : sleep(TOUCH_POLL_S)
      end
      seen.empty? ? "nothing was touched" : seen.join("\n")
    end

    private

    def out_of(result)
      case result[:status]
      when :ok then result[:out]
      when :busy then raise IOError, "busy: #{result[:message]}"
      else raise IOError, result[:message].to_s
      end
    end

    def act(verb, *args) = out_of(@daemon.act(verb, args.map(&:to_s))).to_s
  end

  def self.serve(port:, logdir:, version:)
    DRb.start_service
    robot = new(DRb::DRbObject.new_with_uri("druby://127.0.0.1:#{port}"), logdir: logdir, version: version)
    MCP::Server::Transports::StdioTransport.new(robot.server).open
  end

  def self.to_wav(path, wav)
    said, status = Open3.capture2e("afconvert", "-f", "WAVE", "-d", "LEI16@8000", "-c", "1", path, wav)
    raise ArgumentError, said unless status.success?
  end

  def initialize(daemon, logdir:, version:, to_wav: RobotMcp.method(:to_wav))
    @hands = Hands.new(daemon, logdir: logdir, to_wav: to_wav)
    @version = version
  end

  def server
    MCP::Server.new(name: "stackchan", version: @version, tools: tools,
                    instructions: "Debug and drive the StackChan robot over the Mac's daemon. One controller holds the robot at a time: `busy` means the iPhone or the Watch has it, or it is out of reach. " \
                                  "Nothing here writes firmware, and no result says that the robot is good to use: that is a person's acceptance check.")
  end

  def tools
    TOOLS.map do |name, (description, properties, required, read_only)|
      robot = self
      schema = { properties: properties, required: required, additionalProperties: false }.reject { |key, value| key == :required && value.empty? }
      MCP::Tool.define(name: name.to_s, description: description, input_schema: schema,
                       annotations: { read_only_hint: read_only, destructive_hint: false, open_world_hint: false }) do |server_context: nil, **given|
        robot.answer(name, given)
      end
    end
  end

  def answer(name, given)
    started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
    content = Array(@hands.public_send(name, **given)).map { |part| part.is_a?(String) ? text(part) : part }
    took = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round
    MCP::Tool::Response.new([*content, text("took_ms=#{took}")])
  rescue DRb::DRbConnError
    failed("The daemon does not answer. Start it with `bin/picorake pc:up`.")
  rescue StandardError => e
    failed("#{e.class}: #{e.message}")
  end

  private

  def text(words) = { type: "text", text: words.dup.force_encoding(Encoding::UTF_8).scrub }
  def failed(words) = MCP::Tool::Response.new([text(words)], error: true)
end
