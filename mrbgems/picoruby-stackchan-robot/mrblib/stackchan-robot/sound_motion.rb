module StackChan
  class Robot
    class SoundMotion
      COLOURS   = [[1, 0, 0], [1, 1, 0], [0, 1, 0], [0, 1, 1], [0, 0, 1], [1, 0, 1]]
      COLOUR_MS = 600
      BRIGHTEST = 60
      LOUDNESS_STEPS = 5

      def initialize(display:, led:, dispatcher:, remote:)
        @display    = display
        @led        = led
        @dispatcher = dispatcher
        @remote     = remote
        @moving     = false
        @loudness   = nil
        @colour     = nil
      end

      def tick(now_ms)
        if @remote && @remote.sounding
          move(now_ms)
        elsif @moving
          settle
        end
        @moving
      end

      private

      def move(now_ms)
        @moving = true
        loudness = (@remote.sound_level * LOUDNESS_STEPS + 50) / 100
        colour = (now_ms / COLOUR_MS) % COLOURS.size
        louder = loudness != @loudness
        @dispatcher.current_face.redraw_mouth_open(@display, loudness, LOUDNESS_STEPS) if louder
        shine(COLOURS[colour], BRIGHTEST * loudness / LOUDNESS_STEPS) if louder || colour != @colour
        @loudness = loudness
        @colour = colour
      end

      def shine(rgb, brightness)
        @led.glow(rgb[0] * brightness, rgb[1] * brightness, rgb[2] * brightness)
      end

      def settle
        @moving = false
        @loudness = nil
        @colour = nil
        @dispatcher.current_face.redraw(@display)
        @led.restore
      end
    end
  end
end
