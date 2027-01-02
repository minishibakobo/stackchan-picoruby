module StackChan
  class Robot
    class LinkLoop
      TICK_MS = 20
      CCCD_NOTIFY = "\x01\x00"
      DISCONNECTION_COMPLETE = 0x05

      def initialize(port:, ticker:, on_packet:, clock:, drb:, remote:, release_after: nil)
        @port        = port
        @ticker      = ticker
        @on_packet   = on_packet
        @clock       = clock
        @drb         = drb
        @remote      = remote
        @release_after = release_after
        @active_at = nil
        @end_of_link = nil
      end

      def tick
        event = @port.pop_event(timeout_ms: TICK_MS)
        @port.event_popped
        hand_on(event) if event.is_a?(String)
        @active_at = @clock.call if @drb.service(@port)
        release_if_idle
        @ticker.tick(@clock.call)
        @active_at = @clock.call if @active_at && @remote.sounding
      end

      def central_arrived
        @active_at = @clock.call
      end

      def disconnected
        @active_at = nil
        @drb.disconnected
        @remote.central_gone
      end

      private

      def hand_on(event)
        told_already = event == @end_of_link
        @end_of_link = !told_already && event.getbyte(0) == DISCONNECTION_COMPLETE ? event : nil
        @on_packet.call(event) unless told_already
      end

      def release_if_idle
        return unless @release_after && @active_at
        return if @clock.call - @active_at < @release_after
        @active_at = nil
        @port.disconnect_central
      end
    end
  end
end
