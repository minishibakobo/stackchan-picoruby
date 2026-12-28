module StackChan
  class Robot
    class Ear
      SETTINGS     = [:aec, :filter, :ahead, :barge, :delay, :over_noise, :over_echo, :leak]
      PART         = 1980
      FORGOTTEN_MS = 60_000

      def initialize(chip, badge:, settings: {})
        @chip     = chip
        @badge    = badge
        @open     = false
        @until    = nil
        names = settings.keys
        i = 0
        while i < names.size
          StackchanEar.set(names[i].to_s, settings[names[i]])
          i += 1
        end
      end

      def open
        return true if @open
        @chip.start
        unless StackchanEar.start
          @chip.stop
          return false
        end
        @until = nil
        @open = true
        @badge.on
        true
      end

      def stop
        return false unless @open
        @open = false
        StackchanEar.stop
        begin
          @chip.stop
        ensure
          @badge.off
        end
        true
      end

      def read(room)
        @until = nil
        StackchanEar.read(room > PART ? PART : room)
      end

      def set(name, value)
        StackchanEar.set(name.to_s, value.to_i)
      end

      def probe
        StackchanEar.probe
      end

      def record(samples)
        StackchanEar.record(samples.to_i)
      end

      def tape(at)
        @until = nil
        StackchanEar.tape(at, PART)
      end

      def report
        StackchanEar.report
      end

      def tick(now_ms)
        return unless @open
        @until ||= now_ms + FORGOTTEN_MS
        stop if now_ms >= @until
      end
    end
  end
end
