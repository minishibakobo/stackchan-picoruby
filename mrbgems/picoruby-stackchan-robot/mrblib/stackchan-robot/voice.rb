module StackChan
  class Robot
    class Voice
      SAMPLE_RATE = 24000
      STREAM_RATE = 8000
      LOUDNESS    = 60

      def initialize(speaker)
        @speaker = speaker
      end

      def say(text, loudness = nil)
        return false if busy?
        @speaker.rate = SAMPLE_RATE
        StackchanVoice.start(text, loudness || LOUDNESS)
      end

      def open_stream
        return false if busy?
        @speaker.rate = STREAM_RATE
        StackchanStream.open
      end

      def busy?
        speaking? || StackchanStream.playing?
      end

      def speaking?
        StackchanVoice.state == StackchanVoice::WORKING
      end

      def level
        StackchanStream.level
      end

      def report
        StackchanVoice.report
      end

      def stream_report
        StackchanStream.report
      end
    end
  end
end
