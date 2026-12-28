module StackChan
  class Robot
    class Screen
      def initialize(panel, handlers, clock: -> { Machine.uptime_us })
        @panel    = panel
        @handlers = handlers
        @clock    = clock
        @reads    = 0
        @fails    = 0
        @taps     = 0
        @last     = nil
        @slowest  = 0
      end

      def poll
        @reads += 1
        began = @clock.call
        begin
          tap = @panel.poll
        rescue IOError
          @fails += 1
          return nil
        end
        took = @clock.call - began
        @slowest = took if took > @slowest
        return nil unless tap
        @taps += 1
        @last = tap
      end

      def handler_for(tap)
        i = 0
        while i < @handlers.size
          entry = @handlers[i]
          return entry[2] if within?(entry[0], tap[0]) && within?(entry[1], tap[1])
          i += 1
        end
        nil
      end

      def report
        last = @last || [-1, -1]
        "reads:#{@reads},fails:#{@fails},taps:#{@taps},x:#{last[0]},y:#{last[1]},slowest_us:#{@slowest}"
      end

      private

      def within?(range, value)
        range.nil? || range.include?(value)
      end
    end
  end
end
