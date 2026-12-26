module StackChan
  class Controller
    class Session
      STREAM_PART         = 4096
      STREAM_YIELD_MS     = 10
      STREAM_WAIT_MS      = 200
      SOUND_POLL_MS       = 300
      SPEAKER_LIMIT_MS    = 15_000
      SOUND_LIMIT_MS      = 120_000
      THINKING            = "ちょっと考え中みたい"
      AMP_STEP_DB         = 3
      AMP_MIN_DB          = -96

      attr_reader :state
      attr_accessor :voice_gain

      def initialize(central:, engine:, voice: nil, log:)
        @central        = central
        @engine         = engine
        @voice          = voice
        @log            = log
        @state          = { last_face: nil, last_say: nil, last_heard: nil, last_action: nil }
        @voice_gain     = nil
        @streaming      = false
        @stopped        = false
      end

      def amp_volume(level = nil)
        db = @engine.linked do
          if level == :down || level == :up
            now = @central.amp_volume(nil)
            now.nil? ? nil : @central.amp_volume(step(now, level))
          else
            @central.amp_volume(level)
          end
        end
        record(:amp_volume)
        db
      end

      def face(name)
        @engine.linked { @central.send { |b| b.face(name.to_sym) } }
        record(:face, last_face: name.to_s)
        nil
      end

      def led(side, color, mode: :solid)
        @engine.linked { @central.send { |b| b.led(color, side: side, mode: mode) } }
        record(:led)
        nil
      end

      def servo(yaw_left: nil, yaw_right: nil, pitch_up: nil, time_ms: nil, velocity: nil)
        detail = @engine.linked do
          @central.send do |b|
            b.head(yaw_left: yaw_left, yaw_right: yaw_right, pitch_up: pitch_up, time_ms: time_ms, velocity: velocity)
          end
          @central.last_detail_frame
        end
        record(:servo)
        detail
      end

      def torque(on)
        @engine.linked { @central.send { |b| b.torque(on: on) } }
        record(:torque)
        nil
      end

      def selftest
        detail = @engine.linked do
          @central.send { |b| b.selftest }
          @central.last_detail_frame
        end
        record(:selftest)
        detail
      end

      def read_pos
        detail = @engine.linked do
          @central.send { |b| b.read_pos }
          @central.last_detail_frame
        end
        parsed = Calibration.parse_raw_detail(detail.to_s)
        raise DeviceError, Calibration::UNKNOWN_POSITION if parsed[:yaw_raw].nil? || parsed[:pitch_raw].nil?
        parsed
      end

      def text(s, face: nil)
        index = face.is_a?(Symbol) ? Stackchan::BLE::FrameCodec::FACE_INDICES.fetch(face) : face
        @engine.linked { @central.raw_send(Stackchan::AI::FrameText.build(face_index: index, text: s)) }
        nil
      end

      def speak_audio(ulaw, text = nil)
        stream(text) { |at| ulaw.byteslice(at, STREAM_PART) }
      end

      def stream(text = nil)
        @engine.linked do
          @engine.unlocked { sleep_ms STREAM_YIELD_MS } while @streaming
          @streaming = true
          begin
            when_speaker_is_free { @central.stream_open(text) }
            @stopped = false
            coder = Adpcm.new
            at = 0
            room = 0
            while !@stopped && (part = @engine.unlocked { yield at }) && !part.empty?
              data = @engine.unlocked { coder.encode(part) }
              room = wait_for_room(data.bytesize, room)
              break if @stopped
              room = pushed(@central.stream_push(data))
              at += part.bytesize
              @engine.unlocked { sleep_ms STREAM_YIELD_MS }
            end
            @central.stream_finish unless @stopped
          ensure
            @streaming = false
          end
          wait_until_quiet
        end
        nil
      end

      def say(text, gain: nil, rate: nil)
        v = voice
        @engine.linked do
          @log.call("[checkpoint] synth_start")
          ulaw = @engine.unlocked { v.synthesize(text, gain || @voice_gain, rate) }
          @log.call("[checkpoint] synth_done bytes=#{ulaw ? ulaw.bytesize : 0}")
          speak_audio(ulaw, text) if ulaw
          record(:say, last_say: text)
          ulaw ? "OK say bytes=#{ulaw.bytesize}" : "NG say: synthesis failed or timed out"
        end
      end

      def tell(text)
        @engine.linked do
          when_speaker_is_free { @central.call_front(:say, [text]) }
          wait_until_quiet
          line = @central.call_front(:voice, [])[0].to_s
          spoken = line.start_with?("<voice:done")
          @log.call("tell #{line.chomp}") unless spoken
          record(:tell, last_say: text) if spoken
          spoken
        end
      end

      def play(path, title = nil)
        v = voice
        stream(title) { |at| v.music(path, at, STREAM_PART) }
        record(:play)
        "OK play=#{title || path}"
      end

      def stop
        @stopped = true
        stopped = @engine.linked { @central.call_front(:stream_stop, []) }
        record(:stop)
        stopped
      end

      def chat(text, speak: true)
        v = voice
        @engine.linked do
          heard = @state.dup
          reply = @engine.unlocked { v.respond(text, heard) }
          record(:chat, last_heard: text)
          if reply
            @engine.reply_handlers.each { |h| h.call(self, reply) }
            tell(reply) || say(reply) if speak
          elsif speak
            tell(THINKING)
          end
          reply
        end
      end

      def remote(msg, *args)
        lines = @engine.linked { @central.call_front(msg.to_sym, args) }
        record(:remote)
        lines
      end

      private

      def voice
        raise ArgumentError, "no voice: say and chat need synthesize and respond" unless @voice
        @voice
      end

      def when_speaker_is_free
        waited = 0
        until yield
          raise DeviceError, "the speaker is in use" if waited >= SPEAKER_LIMIT_MS
          @engine.unlocked { sleep_ms STREAM_WAIT_MS }
          waited += STREAM_WAIT_MS
        end
      end

      def wait_for_room(bytes, room)
        return room if room >= bytes
        while !@stopped && (room = pushed(@central.stream_push(""))) < bytes
          @engine.unlocked { sleep_ms STREAM_WAIT_MS }
        end
        room
      end

      def pushed(room)
        raise DeviceError, "the robot closed the stream" if room < 0
        room
      end

      def wait_until_quiet
        waited = 0
        while @central.sounding?
          raise TimeoutError, "sound did not end" if waited >= SOUND_LIMIT_MS
          @engine.unlocked { sleep_ms SOUND_POLL_MS }
          waited += SOUND_POLL_MS
        end
      end

      def step(now, level)
        target = now + (level == :up ? AMP_STEP_DB : -AMP_STEP_DB)
        return 0 if target > 0
        return AMP_MIN_DB if target < AMP_MIN_DB
        target
      end

      def record(action, extras = {})
        @state[:last_action] = action.to_s
        extras.each { |k, v| @state[k] = v }
      end
    end
  end
end
