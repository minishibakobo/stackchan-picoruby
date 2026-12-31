module StackChan
  class Robot
    class Remote
      BUILT_INS = [:about, :command, :stack_free, :touches, :stream_open, :stream_push, :stream_finish, :stream_stop,
                   :stream, :sounding, :servo_health, :amp_volume, :memory, :say, :voice, :screen,
                   :camera_start, :camera_stop, :camera_shoot, :camera_size, :camera_part, :camera,
                   :live_start, :live_stop, :live,
                   :hear_open, :hear_read, :hear_stop, :hear_set, :hear_probe, :hear_record, :hear_tape, :hear, :pace]

      TOUCH_QUEUE_CAP = 16
      TOUCH_KEPT_MS   = 3000
      SLOW_MS         = 100

      class Lines < Array
        def write(s)
          push(s)
        end
      end

      attr_reader :exposed

      def initialize(dispatcher, remote_handlers: {}, speaker: nil, head: nil, voice: nil, screen: nil, camera: nil, ear: nil)
        @dispatcher   = dispatcher
        @exposed      = BUILT_INS + remote_handlers.keys
        @speaker      = speaker
        @head         = head
        @voice        = voice
        @screen       = screen
        @camera       = camera
        @ear          = ear
        @touch_queue  = []
        @touched_at   = []
        @paced_at     = nil
        count_pace_afresh
        names = remote_handlers.keys
        i = 0
        while i < names.size
          define_handler(names[i], remote_handlers[names[i]])
          i += 1
        end
      end

      def command(frame)
        pairs = {}
        keys = frame.keys
        i = 0
        while i < keys.size
          pairs[keys[i].to_s] = frame[keys[i]].to_s
          i += 1
        end
        lines = Lines.new
        @dispatcher.handle_to(pairs, lines)
        lines
      end

      def about
        lines = Lines.new
        lines.write("<about:version:#{VERSION},commit:#{COMMIT}>\n")
        lines
      end

      def stack_free
        free = Object.const_defined?(:StackchanBoard) ? StackchanBoard.stack_free : "unknown"
        lines = Lines.new
        lines.write("<stack_free:#{free}>\n")
        lines
      end

      def memory(gc = nil)
        GC.start if gc
        stats = Object.const_defined?(:PicoRubyVM) ? PicoRubyVM.memory_statistics : {}
        keys = stats.keys
        pairs = []
        counts = ObjectSpace.count_objects
        names = [:TOTAL, :FREE, :T_STRING, :T_ARRAY, :T_HASH, :T_OBJECT, :T_DATA, :T_PROC, :T_ENV]
        n = 0
        while n < names.size
          pairs << "#{names[n]}:#{counts[names[n]]}" if counts.key?(names[n])
          n += 1
        end
        i = 0
        while i < keys.size
          pairs << "#{keys[i]}:#{stats[keys[i]]}"
          i += 1
        end
        lines = Lines.new
        lines.write("<memory:#{pairs.join(',')}>\n")
        lines
      end

      def push_touch(touch, now_ms)
        @touch_queue.push(touch)
        @touched_at.push(now_ms)
        forget_first_touch while @touch_queue.size > TOUCH_QUEUE_CAP
      end

      def forget_touches(now_ms)
        forget_first_touch while @touched_at.size > 0 && now_ms - @touched_at[0] >= TOUCH_KEPT_MS
      end

      def touches
        queued = @touch_queue
        @touch_queue = []
        @touched_at  = []
        queued
      end

      def screen
        lines = Lines.new
        lines.write(@screen ? "<screen:#{@screen.report}>\n" : "?\n")
        lines
      end

      def camera_start(seconds = Camera::RUN_S)
        camera = @camera
        camera ? camera.start(seconds) : false
      end

      def camera_stop
        camera = @camera
        camera ? camera.stop : false
      end

      def camera_shoot(quality = Camera::QUALITY)
        camera = @camera
        camera ? camera.shoot(quality) : false
      end

      def camera_size
        camera = @camera
        camera ? camera.size : -1
      end

      def camera_part(at)
        camera = @camera
        camera ? camera.part(at) : ""
      end

      def camera
        lines = Lines.new
        lines.write(@camera ? "<camera:#{@camera.report}>\n" : "?\n")
        lines
      end

      def live_start(seconds = Camera::RUN_S, quality = Camera::LIVE_QUALITY)
        camera = @camera
        camera ? camera.start_live(seconds, quality) : false
      end

      def live_stop
        camera = @camera
        camera ? camera.stop : false
      end

      def live
        lines = Lines.new
        lines.write(@camera ? "<live:#{StackchanLive.report}>\n" : "?\n")
        lines
      end

      def hear_open
        ear = @ear
        ear ? ear.open : false
      end

      def hear_read(room = Ear::PART)
        ear = @ear
        ear ? ear.read(room) : ""
      end

      def hear_stop
        ear = @ear
        ear ? ear.stop : false
      end

      def hear_set(name, value)
        ear = @ear
        ear ? ear.set(name, value) : false
      end

      def hear_probe
        ear = @ear
        ear ? ear.probe : false
      end

      def hear_record(samples)
        ear = @ear
        ear ? ear.record(samples) : false
      end

      def hear_tape(at)
        ear = @ear
        ear ? ear.tape(at) : ""
      end

      def hear
        lines = Lines.new
        lines.write(@ear ? "<hear:#{@ear.report}>\n" : "?\n")
        lines
      end

      def paced(now_ms)
        took = @paced_at ? now_ms - @paced_at : 0
        @paced_at = now_ms
        @rounds += 1
        @slowest = took if took > @slowest
        @slow += 1 if took > SLOW_MS
      end

      def pace
        lines = Lines.new
        lines.write("<pace:rounds:#{@rounds},slowest_ms:#{@slowest},over_#{SLOW_MS}_ms:#{@slow}>\n")
        count_pace_afresh
        lines
      end

      def central_gone
        ear = @ear
        ear.central_gone if ear
      rescue => e
        puts "[application] the ear did not stop: #{e.class}: #{e.message}"
      ensure
        camera = @camera
        camera.central_gone if camera
      end

      def say(s, loudness = nil)
        voice = @voice
        return false if voice.nil? || !voice.say(s, loudness)
        command({ "text" => s })
        true
      end

      def stream_open(shown = nil)
        voice = @voice
        return false if voice.nil? || !voice.open_stream
        command({ "text" => shown }) if shown
        true
      end

      def stream_push(bytes)
        StackchanStream.push(bytes)
      end

      def stream_finish
        StackchanStream.finish
      end

      def stream_stop
        StackchanStream.stop
      end

      def stream
        lines = Lines.new
        lines.write(@voice ? "<stream:#{@voice.stream_report}>\n" : "?\n")
        lines
      end

      def sound_level
        @voice.level
      end

      def sounding
        !@voice.nil? && @voice.busy?
      end

      def voice
        lines = Lines.new
        lines.write(@voice ? "<voice:#{@voice.report}>\n" : "?\n")
        lines
      end

      def amp_volume(db = nil)
        speaker = @speaker
        return nil unless speaker
        speaker.volume_db = db unless db.nil?
        speaker.volume_db
      end

      def servo_health
        lines = Lines.new
        if @head.nil?
          lines.write("?\n")
          return lines
        end
        health = @head.read_health
        yaw_err, yaw_status = health[:yaw]
        pitch_err, pitch_status = health[:pitch]
        lines.write("<yaw_err:#{err_label(yaw_err)},yaw_status:#{status_label(yaw_status)}," \
                    "pitch_err:#{err_label(pitch_err)},pitch_status:#{status_label(pitch_status)}>\n")
        lines
      end

      private

      def count_pace_afresh
        @rounds  = 0
        @slowest = 0
        @slow    = 0
      end

      def forget_first_touch
        @touch_queue.shift
        @touched_at.shift
      end

      def define_handler(name, handler)
        return if respond_to?(name, true)
        define_singleton_method(name) { |*args| handler.call(@dispatcher.robot_handle, *args) }
      end

      def err_label(err)
        err.nil? ? "none" : err.to_s
      end

      def status_label(status)
        status.nil? ? "unknown" : status.to_s
      end
    end
  end
end
