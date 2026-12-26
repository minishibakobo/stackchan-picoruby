module StackchanSidecar
  TIMEOUT_MS   = 60_000
  DEFAULT_GAIN = 0.05

  class Service
    def initialize(mind:, ears: nil)
      @mind = mind
      @ears = ears
    end

    def transcribe(blocks)
      @ears.text(blocks)
    end

    def respond(prompt, ctx = {})
      @mind.respond(prompt, ctx)
    end

    def see(jpeg)
      @mind.see(jpeg)
    end

    def music(path, at, count)
      Ulaw.encode_pcm(Wav.samples(path, at, count), DEFAULT_GAIN)
    end
  end

  class StubService
    def respond(prompt, ctx = {})
      "stub返答:#{prompt}"[0, 19]
    end

    def see(jpeg)
      "#{jpeg.bytesize} bytesの写真"
    end

    def transcribe(blocks)
      "stub聞き取り:#{blocks.bytesize / StackChan::Controller::Hearing::BLOCK}"
    end
  end

  class Ears
    def initialize(dir, tag, command: nil, run: nil)
      @wav_path = "#{dir}/sidecar-heard-#{tag}.wav"
      @run = run || ->(path) { Ears.transcribe(command, path) }
    end

    def self.transcribe(command, path)
      io = IO.popen("perl -e 'alarm shift; exec @ARGV or exit 127' #{TIMEOUT_MS / 1000} '#{command}' '#{path}'")
      text = io.read
      io.close
      text
    end

    def text(blocks)
      File.open(@wav_path, "wb") { |f| f.write(StackChan::Controller::Hearing.wav(blocks)) }
      @run.call(@wav_path).to_s.strip
    ensure
      File.delete(@wav_path) if File.exist?(@wav_path)
    end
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
            left = size - at * 2
            return "" if left <= 0
            f.seek(pos + at * 2)
            return f.read(left < count * 2 ? left : count * 2).to_s
          end
          pos += size + (size % 2)
          f.seek(pos)
        end
        raise FormatError, "no data chunk"
      end
    end

    def self.u32le(s, off)
      s.getbyte(off) | (s.getbyte(off + 1) << 8) | (s.getbyte(off + 2) << 16) | (s.getbyte(off + 3) << 24)
    end
  end

  module Ulaw
    BIAS = 0x84
    CLIP = 32635

    def self.exponent(v)
      e = 0
      while v > 1 && e < 7
        v >>= 1
        e += 1
      end
      e
    end

    def self.encode_sample(sample)
      sample = -32768 if sample < -32768
      sample = 32767 if sample > 32767
      sign = sample < 0 ? 0x80 : 0x00
      mag = sample < 0 ? -sample : sample
      mag = CLIP if mag > CLIP
      mag += BIAS
      exp = exponent((mag >> 7) & 0xFF)
      mantissa = (mag >> (exp + 3)) & 0x0F
      (~(sign | (exp << 4) | mantissa)) & 0xFF
    end

    def self.encode_pcm(pcm_le16, gain = 1.0)
      n = pcm_le16.bytesize / 2
      out = "\0" * n
      i = 0
      while i < n
        s = pcm_le16.getbyte(2 * i) | (pcm_le16.getbyte(2 * i + 1) << 8)
        s -= 0x10000 if s >= 0x8000
        s = (s * gain).to_i unless gain == 1.0
        out.setbyte(i, encode_sample(s))
        i += 1
      end
      out
    end
  end
end
