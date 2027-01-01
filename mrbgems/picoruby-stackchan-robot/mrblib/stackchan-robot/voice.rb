module StackChan
  class Robot
    class Voice
      LOUDNESS = 130

      def say(text, loudness = nil)
        return false if busy?
        StackchanVoice.start(text, loudness || LOUDNESS)
      end

      def open_stream
        return false if busy?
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
