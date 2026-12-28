module StackChan
  class Robot
    class Badge
      RADIUS     = 5
      Y          = 11
      BACKGROUND = 0x0000

      def initialize(display:, led:, x:, colour:, lamp:, rgb:)
        @display = display
        @led     = led
        @x       = x
        @colour  = colour
        @lamp    = lamp
        @rgb     = rgb
        @on      = false
      end

      def on
        return if @on
        @on = true
        @display.draw_ellipse(@x, Y, RADIUS, RADIUS, @colour, fill: true)
        @led.lamp(@lamp, @rgb)
      end

      def off
        return unless @on
        @on = false
        side = RADIUS * 2 + 1
        @display.draw_rect(@x - RADIUS, Y - RADIUS, side, side, BACKGROUND, fill: true)
        @led.lamp(@lamp, nil)
      end
    end
  end
end
