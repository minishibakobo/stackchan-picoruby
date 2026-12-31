module StackChan
  class Robot
    class Ticker
      TOUCH_PERIOD_MS = 50
      LED_PERIOD_MS   = 50

      def initialize(display:, led:, touch:, dispatcher:, remote:, screen: nil, camera: nil, ear: nil, touch_handlers: {}, periodic: [])
        @display        = display
        @led            = led
        @touch          = touch
        @screen         = screen
        @camera         = camera
        @ear            = ear
        @dispatcher     = dispatcher
        @remote         = remote
        @motion         = SoundMotion.new(display: display, led: led, dispatcher: dispatcher, remote: remote)
        @touch_handlers = touch_handlers
        @periodic       = periodic
        @periodic_due   = []
        @robot_handle   = dispatcher.robot_handle
        @robot_handle.ticker = self
        @now_ms         = 0
        @touch_at       = nil
        @led_at         = nil
        @open_at        = nil
        @passing_face   = nil
        @next_face      = nil
        @next_face_at   = nil
      end

      def tick(now_ms)
        @now_ms = now_ms
        @remote.paced(now_ms)
        if due?(@touch_at, now_ms, TOUCH_PERIOD_MS)
          @touch_at = now_ms
          @remote.forget_touches(now_ms)
          poll_touch
          poll_screen
          tick_senses
        end
        if due?(@led_at, now_ms, LED_PERIOD_MS)
          @led_at = now_ms
          @led.tick(now_ms) unless @motion.tick(now_ms)
        end
        reopen_eyes(now_ms)
        end_passing_face(now_ms)
        run_periodic(now_ms)
      end

      def reopen_eyes_after(closed_ms)
        @open_at = @now_ms + closed_ms
      end

      def show_face_after(name, ms)
        @passing_face = @dispatcher.current_face
        @next_face    = name
        @next_face_at = @now_ms + ms
      end

      private

      def due?(last, now_ms, period)
        last.nil? || now_ms - last >= period
      end

      def poll_touch
        return unless @touch
        zone = @touch.poll
        return unless zone
        @remote.push_touch(zone, @now_ms)
        handler = @touch_handlers[zone]
        handler.call(@robot_handle) if handler
      rescue => e
        puts "[application] touch poll error: #{e.class}: #{e.message}"
      end

      def poll_screen
        return unless @screen
        tap = @screen.poll
        return unless tap
        @remote.push_touch(tap, @now_ms)
        handler = @screen.handler_for(tap)
        handler.call(@robot_handle, tap[0], tap[1]) if handler
      rescue => e
        puts "[application] tap error: #{e.class}: #{e.message}"
      end

      def tick_senses
        tick_sense(@camera)
        tick_sense(@ear)
      end

      def tick_sense(sense)
        sense.tick(@now_ms) if sense
      rescue => e
        puts "[application] senses error: #{e.class}: #{e.message}"
      end

      def reopen_eyes(now_ms)
        return unless @open_at && now_ms >= @open_at
        @open_at = nil
        @dispatcher.current_face.redraw_eyes_open(@display)
      end

      def end_passing_face(now_ms)
        return unless @next_face_at && now_ms >= @next_face_at
        @next_face_at = nil
        @dispatcher.show_face(@next_face) if @dispatcher.current_face.equal?(@passing_face)
      end

      def run_periodic(now_ms)
        i = 0
        while i < @periodic.size
          entry = @periodic[i]
          due = @periodic_due[i]
          if due.nil?
            @periodic_due[i] = now_ms + entry[0]
          elsif now_ms >= due
            @periodic_due[i] = now_ms + entry[0]
            call_periodic(entry[1])
          end
          i += 1
        end
      end

      def call_periodic(handler)
        handler.call(@robot_handle)
      rescue => e
        puts "[application] periodic error: #{e.class}: #{e.message}"
      end
    end
  end
end
