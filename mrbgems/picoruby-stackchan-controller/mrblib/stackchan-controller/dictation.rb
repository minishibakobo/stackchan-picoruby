module StackChan
  class Controller
    class Dictation
      POLL_MS  = 50
      LIMIT_MS = 60_000

      def initialize(dir:, limit_ms: LIMIT_MS, &recognise)
        @dir       = dir
        @limit_ms  = limit_ms
        @recognise = recognise
        @asked     = 0
      end

      def words(blocks)
        @asked += 1
        sound = "#{@dir}/heard-#{@asked}.wav"
        words = "#{@dir}/heard-#{@asked}.txt"
        File.delete(words) if File.exist?(words)
        File.open("#{sound}.part", "wb") { |f| f.write(Hearing.wav(blocks)) }
        File.rename("#{sound}.part", sound)
        @recognise.call(sound, words) if @recognise
        waited = 0
        until File.exist?(words)
          return "" if waited >= @limit_ms
          sleep_ms POLL_MS
          waited += POLL_MS
        end
        File.open(words, "r") { |f| f.read }.to_s.strip
      ensure
        [sound, words].each { |path| File.delete(path) if path && File.exist?(path) }
      end
    end
  end
end
