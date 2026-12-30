class MacSound
  MUSIC_GAIN   = 0.05
  TRANSCRIBE_S = 60

  def initialize(dir:, transcriber:)
    @dictation = StackChan::Controller::Dictation.new(dir: dir, limit_ms: (TRANSCRIBE_S + 5) * 1000) do |sound, words|
      recognise = "perl -e 'alarm shift; exec @ARGV or exit 127' #{TRANSCRIBE_S} '#{transcriber}' '#{sound}' > '#{words}.part'"
      IO.popen("(#{recognise}; mv '#{words}.part' '#{words}') > /dev/null &").close
    end
  end

  def transcribe(blocks) = @dictation.words(blocks)

  def music(path, at, count)
    Wav.softened(Wav.samples(path, at, count), MUSIC_GAIN)
  end

  module Wav
    class FormatError < StandardError; end

    def self.samples(path, at, count)
      File.open(path, "rb") do |f|
        head = f.read(12).to_s
        raise FormatError, "not a WAVE file" unless head.byteslice(0, 4) == "RIFF" && head.byteslice(8, 4) == "WAVE"
        pos = 12
        while (chunk = f.read(8)) && chunk.bytesize == 8
          size = u32le(chunk, 4)
          pos += 8
          if chunk.byteslice(0, 4) == "data"
            left = size - at
            return "" if left <= 0
            f.seek(pos + at)
            return f.read(left < count ? left : count).to_s
          end
          pos += size + (size % 2)
          f.seek(pos)
        end
        raise FormatError, "no data chunk"
      end
    end

    def self.softened(pcm, gain)
      out = "\0" * (pcm.bytesize / 2 * 2)
      at = 0
      while at < out.bytesize
        sample = pcm.getbyte(at) | (pcm.getbyte(at + 1) << 8)
        sample -= 65536 if sample > 32767
        sample = (sample * gain).to_i
        out.setbyte(at, sample & 255)
        out.setbyte(at + 1, (sample >> 8) & 255)
        at += 2
      end
      out
    end

    def self.u32le(s, off)
      s.getbyte(off) | (s.getbyte(off + 1) << 8) | (s.getbyte(off + 2) << 16) | (s.getbyte(off + 3) << 24)
    end
  end
end
