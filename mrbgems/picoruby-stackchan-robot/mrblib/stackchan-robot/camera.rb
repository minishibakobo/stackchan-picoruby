module StackChan
  class Robot
    class Camera
      EXPANDER_ADDR   = 0x58
      EXPANDER_PORT1  = 0x03
      SENSOR_IN_RESET = 0b10000010
      SENSOR_RUNNING  = 0b10000011
      RESET_MS        = 10
      INTERVAL_MS     = 200
      RUN_S           = 30
      LONGEST_RUN_S   = 600
      EXPOSURE_MS     = 1000
      QUALITY         = 60
      PART            = 2048
      WIDTH           = 40
      THRESHOLD       = 24
      LEAST_CELLS     = 20
      HEAD_SETTLE_MS  = 800
      LIVE_MS         = 100
      LIVE_QUALITY    = 40
      NUMBER_MS       = 1000

      def initialize(i2c, badge:, dispatcher:, handlers: [])
        @i2c        = i2c
        @badge      = badge
        @dispatcher = dispatcher
        @handlers   = handlers
        @running    = false
        @stopping   = false
        @run_ms     = nil
        @until      = nil
        @on_since   = nil
        @quality    = nil
        @seen       = nil
        @live       = false
        @number     = nil
        @number_at  = 0
        @look_at    = 0
        @head_moves = 0
      end

      def start(seconds = RUN_S, interval_ms = INTERVAL_MS)
        return false unless seconds.is_a?(Integer) && seconds > 0 && seconds <= LONGEST_RUN_S
        power_on unless @running
        unless StackchanCamera.start(interval_ms)
          port1(SENSOR_IN_RESET)
          return false
        end
        @running  = true
        @stopping = false
        @run_ms   = seconds * 1000
        @until    = nil
        @badge.on
        true
      end

      def stop
        return false unless @running
        StackchanLive.stop if @live
        @live = false
        StackchanCamera.stop unless @stopping
        @stopping = true
        @quality  = nil
        @on_since = nil
        @seen     = nil
        true
      end

      def start_live(seconds = RUN_S, quality = LIVE_QUALITY)
        return false unless quality.is_a?(Integer) && quality > 0 && quality <= 100
        return false unless start(seconds, LIVE_MS)
        unless StackchanLive.start(quality)
          stop
          return false
        end
        @live = true
        StackchanLive::PSM
      end

      def central_gone
        stop if @live
      end

      def shoot(quality = QUALITY)
        return false if (!@running || @stopping) && !start
        @quality = quality
        true
      end

      def size
        state = StackchanCamera.state
        return -1 if state == :failed || !@running || @stopping
        return 0 if @quality || state == :shooting || state == :starting
        size = StackchanCamera.jpeg_size
        size > 0 ? size : -1
      end

      def part(at)
        StackchanCamera.jpeg_part(at, PART)
      end

      def report
        StackchanCamera.report
      end

      def tick(now_ms)
        show_number(now_ms) if @live || @number
        return unless @running
        state = StackchanCamera.state
        if @stopping
          power_off if state == :off
          return
        end
        @until ||= now_ms + @run_ms
        return stop if state == :failed || now_ms >= @until
        return unless state == :on
        @on_since ||= now_ms
        take_photo if @quality && now_ms - @on_since >= EXPOSURE_MS
        look(now_ms) unless @handlers.empty?
      end

      private

      def show_number(now_ms)
        number = StackchanLive.number
        return if number == @number && (number.nil? || now_ms < @number_at)
        @number = number
        @number_at = now_ms + NUMBER_MS
        @dispatcher.draw_subtitle(number ? "PIN #{(1_000_000 + number).to_s[1, 6]}" : "")
      end

      def power_on
        port1(SENSOR_IN_RESET)
        Machine.delay_ms(RESET_MS)
        port1(SENSOR_RUNNING)
      end

      def power_off
        port1(SENSOR_IN_RESET)
        @running = false
        @badge.off
      end

      def port1(bits)
        @i2c.write(EXPANDER_ADDR, EXPANDER_PORT1, bits)
      end

      def take_photo
        StackchanCamera.shoot(@quality)
        @quality = nil
      end

      def look(now_ms)
        if @dispatcher.head_moves != @head_moves
          @head_moves = @dispatcher.head_moves
          @look_at = now_ms + HEAD_SETTLE_MS
          @seen = nil
        end
        return if now_ms < @look_at
        @look_at = now_ms + INTERVAL_MS
        picture = StackchanCamera.thumbnail
        before = @seen
        @seen = picture
        return unless before && picture
        moved = StackchanAot.motion(before, picture, THRESHOLD)
        amount = moved / 65536
        return if amount < LEAST_CELLS
        x = (moved / 256 % 256 * 2 - WIDTH) * 100 / WIDTH
        i = 0
        while i < @handlers.size
          @handlers[i].call(@dispatcher.robot_handle, x, amount)
          i += 1
        end
      end
    end
  end
end
