module StackChan
  class Robot
    class Dispatcher
      ERROR_FRAME = "?\n"
      ACK_FRAME   = ".\n"

      MODE_TABLE = {
        "s" => :solid,
        "b" => :blink,
        "p" => :breathing,
        "o" => :off,
      }.freeze

      SIDE_TABLE = {
        "L" => :left,
        "R" => :right,
        "B" => :both,
      }.freeze

      SYSTEM_KEYS = %w[torque selftest read]
      HEAD_KEYS   = %w[YL YR PU]
      FRAME_KEYS  = %w[F L R G B S M text T V] + HEAD_KEYS

      SUBTITLE_BAND_Y      = 200
      SUBTITLE_BAND_HEIGHT = 240 - SUBTITLE_BAND_Y
      SUBTITLE_FONT        = "go16"
      SUBTITLE_TEXT_Y      = 212
      SUBTITLE_MARGIN_X    = 4
      SUBTITLE_MAX_CHARS   = 19
      SUBTITLE_FG          = 0xFFFF
      SUBTITLE_BG          = 0x0000

      attr_reader :current_face, :robot_handle, :head_moves

      def initialize(display:, led:, stdout: $stdout, head: nil, speaker: nil,
                     faces:, face_index:, frame_handlers: {})
        raise ArgumentError, "faces: :neutral missing" unless faces[:neutral]
        raise ArgumentError, "faces: :closed missing" unless faces[:closed]
        @display        = display
        @led            = led
        @stdout         = stdout
        @head           = head
        @faces          = faces
        @face_index     = face_index
        @frame_handlers = frame_handlers
        @current_face   = faces[:closed]
        @head_moves     = 0
        @heading        = 0
        @robot_handle = Handle.new(dispatcher: self, display: display, led: led, head: head, speaker: speaker)
      end

      def handle(frame)
        return handle_torque(frame)   if frame.key?("torque")
        return handle_selftest(frame) if frame.key?("selftest")
        return handle_read_pos(frame)  if frame.key?("read")

        servo = HEAD_KEYS.any? { |key| frame.key?(key) }
        return @stdout.write(ERROR_FRAME) if refused?(frame, servo)

        show_face(@face_index[frame["F"]]) if frame.key?("F")
        handle_led(frame) if frame.key?("L")
        draw_subtitle(frame["text"]) if frame.key?("text")
        handle_head(frame) if servo
        ok = run_frame_handlers(frame)
        @stdout.write(ok ? ACK_FRAME : ERROR_FRAME)
        emit_servo_detail if ok && servo
      rescue => e
        puts "[application] dispatch error: #{e.class}: #{e.message}"
        @stdout.write(ERROR_FRAME)
      end

      def handle_to(frame, sink)
        saved = @stdout
        @stdout = sink
        handle(frame)
      ensure
        @stdout = saved
      end

      def show_face(name)
        face = @faces[name]
        return false unless face
        @current_face = face
        face.redraw(@display)
        true
      end

      def draw_subtitle(text)
        return false unless text
        text = text.tr("\r\n", "  ")[0, SUBTITLE_MAX_CHARS]
        @display.draw_rect(0, SUBTITLE_BAND_Y, 320, SUBTITLE_BAND_HEIGHT,
                           SUBTITLE_BG, fill: true)
        @display.draw_text(SUBTITLE_MARGIN_X, SUBTITLE_TEXT_Y, text,
                           font: SUBTITLE_FONT, fg: SUBTITLE_FG, bg: SUBTITLE_BG)
        true
      end

      def move_head(yaw_left, yaw_right, pitch_up, time_ms, velocity)
        return false unless reachable?(yaw_left || yaw_right, pitch_up)
        yaw = yaw_left ? -yaw_left : yaw_right
        @heading = yaw if yaw
        @head_moves += 1
        return true if @head.nil?
        @head.apply(yaw_raw: yaw && Head::SERVO_YAW_ZERO + scaled(yaw, Head::YAW_RANGE_RAW),
                    pitch_raw: pitch_up && Head::SERVO_PITCH_ZERO + scaled(pitch_up, Head::PITCH_RANGE_RAW),
                    time_ms: time_ms, velocity: velocity)
        true
      end

      def turn_head(by, time_ms)
        to = @heading + by
        to = 100 if to > 100
        to = -100 if to < -100
        to < 0 ? move_head(-to, nil, nil, time_ms, 0) : move_head(nil, to, nil, time_ms, 0)
      end

      private

      def refused?(frame, servo)
        return true if frame.keys.any? { |key| !FRAME_KEYS.include?(key) && !@frame_handlers.key?(key) }
        return true if frame.key?("F") && !@faces[@face_index[frame["F"]]]
        return true if frame.key?("L") && !(MODE_TABLE[frame["M"]] && SIDE_TABLE[frame["S"]])
        servo && !reachable?(number(frame, "YL") || number(frame, "YR"), number(frame, "PU"))
      end

      def reachable?(yaw, pitch)
        given = [yaw, pitch].compact
        !given.empty? && given.all? { |percent| percent >= 0 && percent <= 100 }
      end

      def scaled(percent, range) = percent * range / 100

      def number(frame, key) = frame.key?(key) ? frame[key].to_i : nil

      def run_frame_handlers(frame)
        ok = true
        keys = frame.keys
        i = 0
        while i < keys.size
          handler = @frame_handlers[keys[i]]
          ok = handler.call(@robot_handle, frame[keys[i]]) && ok if handler
          i += 1
        end
        ok
      end

      def handle_torque(frame)
        case frame["torque"]
        when "on"
          @head.enable_torque(true) if @head
          show_face(:neutral)
          @stdout.write(ACK_FRAME)
        when "off"
          @head.enable_torque(false) if @head
          show_face(:closed)
          @stdout.write(ACK_FRAME)
        else
          @stdout.write(ERROR_FRAME)
        end
      end

      def handle_selftest(frame)
        unless frame["selftest"] == "run"
          @stdout.write(ERROR_FRAME)
          return
        end
        if @head.nil?
          @stdout.write(ERROR_FRAME)
          return
        end
        @head.selftest
        @stdout.write(ACK_FRAME)
        emit_servo_detail
      end

      def handle_read_pos(frame)
        unless frame["read"] == "pos"
          @stdout.write(ERROR_FRAME)
          return
        end
        if @head.nil?
          @stdout.write(ERROR_FRAME)
          return
        end
        @stdout.write(ACK_FRAME)
        actual = @head.read_actual
        yaw_raw   = actual[:yaw]
        pitch_raw = actual[:pitch]
        yaw_part   = yaw_raw.nil?   ? "yaw_raw:unknown"   : "yaw_raw:#{yaw_raw}"
        pitch_part = pitch_raw.nil? ? "pitch_raw:unknown" : "pitch_raw:#{pitch_raw}"
        @stdout.write("<#{yaw_part},#{pitch_part}>\n")
      end

      def handle_led(frame)
        r = (frame["R"] || "0").to_i
        g = (frame["G"] || "0").to_i
        b = (frame["B"] || "0").to_i
        @led.animate_side(SIDE_TABLE[frame["S"]], r, g, b, MODE_TABLE[frame["M"]])
      end

      def handle_head(frame)
        move_head(number(frame, "YL"), number(frame, "YR"), number(frame, "PU"),
                  number(frame, "T") || 0, number(frame, "V") || 0)
      end

      def emit_servo_detail
        if @head.nil?
          @stdout.write("<YL_actual:unknown,PU_actual:unknown>\n")
          return
        end
        actual = @head.read_actual
        yaw_raw   = actual[:yaw]
        pitch_raw = actual[:pitch]

        yaw_part = if yaw_raw.nil?
          "YL_actual:unknown"
        else
          delta = yaw_raw - Head::SERVO_YAW_ZERO
          if delta >= 0
            mag = delta * 100 / Head::YAW_RANGE_RAW
            "YR_actual:#{mag}"
          else
            mag = (-delta) * 100 / Head::YAW_RANGE_RAW
            "YL_actual:#{mag}"
          end
        end

        pitch_part = if pitch_raw.nil?
          "PU_actual:unknown"
        else
          delta = pitch_raw - Head::SERVO_PITCH_ZERO
          mag = delta >= 0 ? (delta * 100 / Head::PITCH_RANGE_RAW) : 0
          "PU_actual:#{mag}"
        end

        @stdout.write("<#{yaw_part},#{pitch_part}>\n")
      end
    end
  end
end
