class MacMind < StackChan::Controller::Mind
  MUSIC_GAIN   = 0.05
  TRANSCRIBE_S = 60
  SEE_S        = 120
  ANSWER_POLL  = 50

  def initialize(dir:, transcriber:, seer:)
    super(timeout_ms: 60_000)
    @dir = dir
    @transcriber = transcriber
    @seer = seer
    @asked = 0
  end

  def transcribe(blocks)
    answer_of([@transcriber], TRANSCRIBE_S, "heard", "wav", StackChan::Controller::Hearing.wav(blocks))
  end

  def see(jpeg)
    seen = answer_of(@seer, SEE_S, "seen", "jpg", jpeg)
    seen.empty? ? nil : seen
  end

  def music(path, at, count)
    Wav.softened(Wav.samples(path, at, count), MUSIC_GAIN)
  end

  private

  def answer_of(command, seconds, name, kind, bytes)
    @asked += 1
    given = "#{@dir}/#{name}-#{@asked}.#{kind}"
    words = "#{@dir}/#{name}-#{@asked}.txt"
    File.delete(words) if File.exist?(words)
    File.open(given, "wb") { |f| f.write(bytes) }
    argv = [*command, given].map { |word| "'#{word}'" }.join(" ")
    in_background("perl -e 'alarm shift; exec @ARGV or exit 127' #{seconds} #{argv} > '#{words}.part'; mv '#{words}.part' '#{words}'")
    sleep_ms ANSWER_POLL until File.exist?(words)
    File.open(words, "r") { |f| f.read }.to_s.strip
  ensure
    [given, words].each { |path| File.delete(path) if path && File.exist?(path) }
  end

  def in_background(command)
    IO.popen("(#{command}) > /dev/null &").close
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

class StubMind < MacMind
  def respond(prompt, _ctx = {})
    "stub返答:#{prompt}"[0, 19]
  end

  def see(jpeg)
    "#{jpeg.bytesize} bytesの写真"
  end

  def transcribe(blocks)
    "stub聞き取り:#{blocks.bytesize / StackChan::Controller::Hearing::BLOCK}"
  end
end
