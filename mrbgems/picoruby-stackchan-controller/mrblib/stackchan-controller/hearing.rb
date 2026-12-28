module StackChan
  class Controller
    class Hearing
      BLOCK        = 132
      FLAGS_AT     = 3
      SPEECH       = 1
      BEGIN_WINDOW = 6
      BEGIN_VOTES  = 4
      BEFORE       = 12
      PAUSE        = 22
      LONGEST      = 470

      RATE = 8000

      attr_reader :blocks

      def self.wav(blocks)
        pcm = ""
        at = 0
        while at + BLOCK <= blocks.bytesize
          pcm << Adpcm.decode(blocks.byteslice(at, BLOCK))
          at += BLOCK
        end
        "RIFF" + [36 + pcm.bytesize].pack("V") + "WAVEfmt " + [16, 1, 1, RATE, RATE * 2, 2, 16].pack("VvvVVvv") +
          "data" + [pcm.bytesize].pack("V") + pcm
      end

      def initialize
        forget
      end

      def feed(bytes)
        at = 0
        while at + BLOCK <= bytes.bytesize
          block = bytes.byteslice(at, BLOCK)
          at += BLOCK
          @done ? @later << block : hear(block)
        end
      end

      def begun? = @begun
      def done? = @done

      def take
        taken = @blocks
        later = @later
        forget
        feed(later)
        taken
      end

      def forget
        @blocks = ""
        @later  = ""
        @recent = []
        @quiet  = 0
        @begun  = false
        @done   = false
      end

      private

      def hear(block)
        speech = block.getbyte(FLAGS_AT) & SPEECH == 1
        @blocks << block
        return begin_with(speech) unless @begun
        @quiet = speech ? 0 : @quiet + 1
        @done = @quiet >= PAUSE || @blocks.bytesize >= LONGEST * BLOCK
      end

      def begin_with(speech)
        @recent << speech
        @recent.shift if @recent.size > BEGIN_WINDOW
        votes = 0
        @recent.each { |yes| votes += 1 if yes }
        @begun = votes >= BEGIN_VOTES
        spare = @blocks.bytesize - (BEFORE + (@begun ? votes : BEGIN_WINDOW)) * BLOCK
        @blocks = @blocks.byteslice(spare, @blocks.bytesize).to_s if spare > 0
      end
    end
  end
end
