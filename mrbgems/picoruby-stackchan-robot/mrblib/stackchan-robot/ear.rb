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
        @live     = false
        @until    = nil
        names = settings.keys
        i = 0
        while i < names.size
          StackchanEar.set(names[i].to_s, settings[names[i]])
          i += 1
        end
      end

      def open
        return false if @live
        @open || switch_on(false)
      end

      def stop
        return false if @live || !@open
        switch_off
      end

      def central_gone
        switch_off if @open
      end

      def read(room)
        return "" if @live
        @until = nil
        StackchanEar.read(room > PART ? PART : room)
      end

      def set(name, value)
        StackchanEar.set(name.to_s, value.to_i)
      end

      def probe
        !@live && StackchanEar.probe
      end

      def record(samples)
        !@live && StackchanEar.record(samples.to_i)
      end

      def tape(at)
        return "" if @live
        @until = nil
        StackchanEar.tape(at, PART)
      end

      def report
        StackchanEar.report
      end

      def tick(now_ms)
        follow_live
        return if @live || !@open
        @until ||= now_ms + FORGOTTEN_MS
        stop if now_ms >= @until
      end

      private

      def switch_on(live)
        @chip.start
        unless StackchanEar.start(live)
          @chip.stop
          return false
        end
        @until = nil
        @live = live
        @open = true
        @badge.on
        true
      end

      def switch_off
        @open = false
        @live = false
        StackchanEar.stop
        begin
          @chip.stop
        ensure
          @badge.off
        end
        true
      end

      def follow_live
        wanted = StackchanLive.wants_sound
        return if wanted == @live
        return switch_off if @live
        return StackchanLive.refuse_sound(StackchanLive::IN_USE) if @open
        begin
          switch_on(true)
        ensure
          StackchanLive.refuse_sound(StackchanLive::BROKEN) unless @live
        end
      end
    end
  end
end
