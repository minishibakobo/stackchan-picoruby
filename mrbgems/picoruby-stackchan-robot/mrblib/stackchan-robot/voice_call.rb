module StackChan
  class Robot
    class VoiceCall < Voice
      def initialize(ear)
        @ear = ear
        @ear.set(:aec, 0)
        @on = false
      end

      def toggle
        return hang_up if @on
        @on = start
      end

      def ready?
        @on || StackchanCall.ready?
      end

      def busy?
        StackchanCall.on? || super
      end

      def tick
        close if @on && !StackchanCall.on?
      end

      private

      def start
        return false if busy? || !@ear.open
        return true if StackchanCall.start
        @ear.stop
        false
      end

      def hang_up
        StackchanCall.hang_up
        close
      end

      def close
        @on = false
        @ear.stop
      end
    end
  end
end
