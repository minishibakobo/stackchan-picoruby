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
      Wav.softened(Wav.samples(path, at, count), DEFAULT_GAIN)
    end
  end

  class StubService < Service
    def initialize
      super(mind: nil)
    end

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
