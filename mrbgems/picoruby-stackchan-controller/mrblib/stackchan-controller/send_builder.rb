module StackChan
  class Controller
    class SendBuilder
      FACES = { neutral: 0, smile: 1, joy: 2, surprised: 3, sad: 4, angry: 5 }.freeze

      SIDES = { left: "R", right: "L", both: "B" }.freeze

      MODES = { solid: "s", blink: "b", breathing: "p", off: "o" }.freeze

      LED_COLORS = {
        red:     [255, 0,   0],
        green:   [0,   255, 0],
        blue:    [0,   0,   255],
        yellow:  [255, 255, 0],
        cyan:    [0,   255, 255],
        magenta: [255, 0,   255],
        white:   [255, 255, 255],
        off:     [0,   0,   0],
      }.freeze

      def initialize
        @frames = {}
      end

      def face(name)
        @frames[:face] = { "F" => fetch(FACES, name, "face") }
      end

      def text(s)
        @frames[:text] = { "text" => s }
      end

      def led(color, side: :both, mode: :solid)
        r, g, b = fetch(LED_COLORS, color, "LED color")
        @frames[[:led, side]] = { "L" => 1, "R" => r, "G" => g, "B" => b,
                                  "S" => fetch(SIDES, side, "side"), "M" => fetch(MODES, mode, "mode") }
      end

      def head(yaw_left: nil, yaw_right: nil, pitch_up: nil, time_ms: nil, velocity: nil)
        raise ArgumentError, "head: yaw_left and yaw_right are mutually exclusive" if yaw_left && yaw_right
        raise ArgumentError, "head needs yaw_left, yaw_right or pitch_up" unless yaw_left || yaw_right || pitch_up
        frame = {}
        frame["YL"] = yaw_left  if yaw_left
        frame["YR"] = yaw_right if yaw_right
        frame["PU"] = pitch_up  if pitch_up
        frame["T"]  = time_ms   if time_ms
        frame["V"]  = velocity  if velocity && !time_ms
        @frames[:head] = frame
      end

      def torque(on:)
        @frames[:torque] = { "torque" => (on ? "on" : "off") }
      end

      def selftest
        @frames[:selftest] = { "selftest" => "run" }
      end

      def read_pos
        @frames[:read_pos] = { "read" => "pos" }
      end

      def to_frames
        @frames.values
      end

      private

      def fetch(table, key, what)
        table.fetch(key) { raise ArgumentError, "unknown #{what}: #{key.inspect}" }
      end
    end
  end
end
