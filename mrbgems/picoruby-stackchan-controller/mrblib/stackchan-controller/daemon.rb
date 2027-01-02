module StackChan
  class Controller
    class Daemon
      TICK_MS = 250
      TOUCH_ZONE_NAMES = { 0 => :back, 1 => :right, 2 => :left }
      LISTEN_CAP = 16
      TAP_FRESH_MS = 3_000
      CALLERS = 2
      CONNECTED_LINE = "Connected; dRuby pair bound"

      attr_reader :session, :reply_handlers

      def initialize(link:, central:, voice: nil, port: 8787, host: "127.0.0.1",
                     clock: -> { Machine.board_millis }, log: nil, actions: {})
        @link           = link
        @ble            = central
        @port           = port
        @host           = host
        @clock          = clock
        @log_fn         = log || ->(line) { $stderr.write("[stackchand] #{line}\n"); $stderr.flush }
        @session        = Session.new(central: central, engine: self, voice: voice, log: @log_fn)
        @token          = Task::Queue.new
        @token.push(true)
        @holder         = nil
        @touch_handlers = []
        @tap_handlers   = []
        @reply_handlers = []
        @every          = []
        @listen         = []
        @acting         = 0
        @actions        = actions
        @link.on_lost   = -> { @listen.clear }
      end

      def on_touch(&blk)
        @touch_handlers << blk
        self
      end

      def on_tap(&blk)
        @tap_handlers << blk
        self
      end

      def on_reply(&blk)
        @reply_handlers << blk
        self
      end

      def every(ms, &blk)
        @every << { ms: ms, blk: blk, last_at: nil }
        self
      end

      def linked
        return yield if @holder && @holder == Task.current
        with_link { yield }
      end

      def unlocked
        generation = @link.generation
        held = @holder
        @holder = nil
        @token.push(true)
        begin
          result = yield
        ensure
          @token.pop
          @holder = held
        end
        if @link.generation != generation || @link.state == :released || @link.state == :busy
          raise LinkChanged, "link changed while the token was handed back"
        end
        result
      end

      def start
        begin
          with_link {}
        rescue Busy => e
          log "busy: #{e.message}"
        rescue OtherVersion => e
          log e.message
        end
        DRb.start_service("druby://#{@host}:#{@port}", self)
        @server_task    = answer(DRb.primary_server)
        start_tick
        log "listening on druby://#{@host}:#{@port}"
        self
      end

      def join
        @server_task.join
      end

      def status
        @link.status.merge(
          version:       VERSION,
          robot_version: @ble.robot_version,
          robot_commit:  @ble.robot_commit,
          ble_connected: @ble.connected?,
          last_face:     @session.state[:last_face],
          last_action:   @session.state[:last_action],
          host:          @host,
          port:          @port,
        )
      end

      def actions
        Controller.listing(@actions)
      end

      def act(name, arg = nil)
        key = name.to_s.to_sym
        unless BUILTINS.include?(key) || @actions.key?(key)
          return { status: :unknown, out: nil, message: "unknown action: #{key}" }
        end
        begin
          { status: :ok, out: perform(key, arg), message: nil }
        rescue Busy => e
          { status: :busy, out: nil, message: e.message }
        rescue StandardError => e
          log "act #{key} #{e.class}: #{e.message}"
          { status: :error, out: nil, message: e.message }
        end
      end

      def serve_one(server)
        server.accept
      rescue => e
        return unless server.alive?
        log "caller gone: #{e.class}: #{e.message}"
        sleep_ms TICK_MS
      end

      def tick
        hold do
          begin
            @link.tick(expire: @acting == 0)
          rescue StandardError => e
            log "tick #{e.class}: #{e.message}"
          end
          dispatch_touches
          run_every
        end
      end

      def remote(msg, args = [])
        { status: :ok, out: with_link { @session.remote(msg, *args) }, message: nil }
      rescue Busy => e
        { status: :busy, out: nil, message: e.message }
      rescue StandardError => e
        log "remote #{msg} #{e.class}: #{e.message}"
        { status: :error, out: nil, message: e.message }
      end

      def poll_touch
        hold do
          held = @link.state == :held
          @link.listening! if held
          event = @listen.shift
          event || (held ? nil : { released: true })
        end
      end

      private

      def perform(key, arg)
        case key
        when :connect
          with_link {}
          CONNECTED_LINE
        when :status
          status
        when :calibrate
          calibrate(Args.new(arg))
        when :amp_volume
          db = with_link { @session.amp_volume(amp_level(first_word(arg))) }
          "OK amp_volume=#{db.nil? ? 'unknown' : db}"
        else
          action = @actions[key]
          args = Args.new(arg, flags: action[:flags])
          return action[:blk].call(@session, args) unless action[:link]
          with_link { action[:blk].call(@session, args) }
        end
      end

      def calibrate(args)
        case args[0]
        when "begin"
          with_link { @session.torque(false) }
          "OK calibrate begin"
        when "sample"
          sample_pose((args[1] || "3").to_i)
        when "end"
          with_link { @session.torque(true) }
          "OK calibrate end"
        else
          raise ArgumentError, "calibrate: begin | sample N | end"
        end
      end

      def sample_pose(n)
        readings = []
        i = 0
        while i < n
          readings << with_link { @session.read_pos }
          i += 1
        end
        {
          yaw_raw:   Calibration.median(readings.map { |r| r[:yaw_raw] }),
          pitch_raw: Calibration.median(readings.map { |r| r[:pitch_raw] }),
        }
      end

      def first_word(arg)
        (arg.is_a?(Array) ? arg[0] : arg).to_s.strip
      end

      def amp_level(text)
        return nil if text.empty?
        return text.to_sym if text == "down" || text == "up"
        number(text)
      end

      def number(text)
        body = text.start_with?("-") ? text[1, text.size - 1].to_s : text
        dots = 0
        ok = !body.empty?
        body.each_char do |c|
          if c == "."
            dots += 1
          elsif c < "0" || c > "9"
            ok = false
          end
        end
        raise ArgumentError, "not a number: #{text}" unless ok && dots <= 1 && body != "."
        dots == 1 ? text.to_f : text.to_i
      end

      def with_link
        hold do
          @acting += 1
          begin
            @link.act { yield }
          ensure
            @acting -= 1
            dispatch_touches
          end
        end
      end

      def hold
        @token.pop
        @holder = Task.current
        begin
          yield
        ensure
          @holder = nil
          @token.push(true)
        end
      end

      def dispatch_touches
        return unless @acting == 0
        while (entry = @link.touches.shift)
          touch, at = entry
          touch.is_a?(Array) ? tapped(touch[0], touch[1], at) : touched(touch)
        end
      end

      def touched(zone)
        name = TOUCH_ZONE_NAMES[zone]
        heard({ zone: zone, name: name })
        @touch_handlers.each do |h|
          handler("on_touch") { h.call(@session, name) }
        end
      end

      def tapped(x, y, at)
        heard({ tap: [x, y] })
        @session.state[:last_tap] = "#{x},#{y}"
        return if @clock.call - at > TAP_FRESH_MS
        @tap_handlers.each do |h|
          handler("on_tap") { h.call(@session, x, y) }
        end
      end

      def heard(event)
        @listen << event
        @listen.shift while @listen.size > LISTEN_CAP
      end

      def run_every
        return unless @acting == 0
        now = @clock.call
        @every.each do |e|
          unless @link.state == :held
            e[:last_at] = nil
            next
          end
          if e[:last_at].nil?
            e[:last_at] = now
          elsif now - e[:last_at] >= e[:ms]
            e[:last_at] = now
            handler("every") { e[:blk].call(@session) }
          end
        end
      end

      def handler(what)
        @acting += 1
        begin
          guarded(what) { yield }
        ensure
          @acting -= 1
        end
      end

      def guarded(what)
        yield
      rescue ConnectionError => e
        log "#{what} #{e.class}: #{e.message}"
        @link.lost!
      rescue TimeoutError => e
        log "#{what} #{e.class}: #{e.message}"
        @link.lost! if @ble.lost?
      rescue StandardError => e
        log "#{what} #{e.class}: #{e.message}"
      end

      def answer(server)
        daemon = self
        tasks = []
        while tasks.size < CALLERS
          tasks << Task.new(name: "caller #{tasks.size}") do
            daemon.serve_one(server) while server.alive?
          end
        end
        tasks[0]
      end

      def start_tick
        daemon = self
        Task.new(name: "tick") do
          while true
            sleep_ms TICK_MS
            daemon.tick
          end
        end
      end

      def log(msg)
        @log_fn.call(msg)
      end
    end
  end
end
