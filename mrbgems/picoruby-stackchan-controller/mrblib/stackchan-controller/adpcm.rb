module StackChan
  class Controller
    class Adpcm
      STEPS = [7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97,
               107, 118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724,
               796, 876, 963, 1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026,
               4428, 4871, 5358, 5894, 6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500,
               20350, 22385, 24623, 27086, 29794, 32767]
      MOVES = [-1, -1, -1, -1, 2, 4, 6, 8]
      HEARD_HEAD = 4

      def self.decode(block)
        predicted = block.getbyte(0) | (block.getbyte(1) << 8)
        predicted -= 65536 if predicted > 32767
        index = block.getbyte(2)
        out = "\0" * ((block.bytesize - HEARD_HEAD) * 4)
        at = 0
        i = HEARD_HEAD
        while i < block.bytesize
          byte = block.getbyte(i)
          half = 0
          while half < 2
            code = half == 0 ? byte & 15 : byte >> 4
            step = STEPS[index]
            change = step >> 3
            change += step if code & 4 != 0
            change += step >> 1 if code & 2 != 0
            change += step >> 2 if code & 1 != 0
            predicted += code & 8 == 0 ? change : -change
            predicted = 32767 if predicted > 32767
            predicted = -32768 if predicted < -32768
            index += MOVES[code & 7]
            index = 0 if index < 0
            index = 88 if index > 88
            out.setbyte(at, predicted & 255)
            out.setbyte(at + 1, (predicted >> 8) & 255)
            at += 2
            half += 1
          end
          i += 1
        end
        out
      end

      def initialize
        @predicted = 0
        @index = 0
      end

      def encode(ulaw)
        pairs = (ulaw.bytesize + 1) / 2
        out = "\0" * pairs
        i = 0
        while i < pairs
          low = code(sample(ulaw.getbyte(2 * i)))
          byte = ulaw.getbyte(2 * i + 1)
          out.setbyte(i, low | (code(byte ? sample(byte) : 0) << 4))
          i += 1
        end
        out
      end

      private

      def sample(byte)
        u = byte ^ 0xFF
        t = (((u & 0x0F) << 3) + 0x84) << ((u & 0x70) >> 4)
        (u & 0x80) == 0 ? t - 0x84 : 0x84 - t
      end

      def code(sample)
        step = STEPS[@index]
        diff = sample - @predicted
        code = 0
        if diff < 0
          code = 8
          diff = -diff
        end
        change = step >> 3
        if diff >= step
          code |= 4
          diff -= step
          change += step
        end
        if diff >= step >> 1
          code |= 2
          diff -= step >> 1
          change += step >> 1
        end
        if diff >= step >> 2
          code |= 1
          change += step >> 2
        end
        @predicted += (code & 8) == 0 ? change : -change
        @predicted = 32767 if @predicted > 32767
        @predicted = -32768 if @predicted < -32768
        @index += MOVES[code & 7]
        @index = 0 if @index < 0
        @index = 88 if @index > 88
        code
      end
    end
  end
end
