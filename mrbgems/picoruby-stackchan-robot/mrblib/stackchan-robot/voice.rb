module StackChan
  class Robot
    class Voice
      SAMPLE_RATE = 24000

      def initialize(speaker)
        @speaker = speaker
      end

      def say(text)
        return false if busy?
        @speaker.rate = SAMPLE_RATE
        StackchanVoice.start(text)
      end

      def busy?
        StackchanVoice.state == StackchanVoice::WORKING
      end

      def report
        StackchanVoice.report
      end
    end
  end
end
