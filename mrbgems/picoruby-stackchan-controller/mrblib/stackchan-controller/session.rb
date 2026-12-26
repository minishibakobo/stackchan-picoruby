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
      PHOTO_QUALITY       = 60
      PHOTO_POLL_MS       = 200
      PHOTO_LIMIT_MS      = 10_000
      HEAR_PART           = 1980
      HEAR_POLL_MS        = 250
      LISTEN_LIMIT_MS     = 15_000
      UTTERANCE_LIMIT_MS  = 16_000
      CONVERSATION_END_MS = 20_000
      NOTHING_SEEN        = "何が写っているかは見分けられなかった"
      AMP_STEP_DB         = 3
      AMP_MIN_DB          = -96

      attr_reader :state

      def initialize(central:, engine:, voice: nil, log:)
        @central        = central
        @engine         = engine
        @voice          = voice
        @log            = log
        @state          = { last_face: nil, last_say: nil, last_heard: nil, last_tap: nil, last_action: nil }
        @streaming      = false
        @stopped        = false
        @hearing        = nil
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
          forget_own_sound(@central.call_front(:stream, [])[0].to_s) if @hearing
        end
        nil
      end

      def tell(text)
        @engine.linked do
          when_speaker_is_free { @central.call_front(:say, [text]) }
          wait_until_quiet
          line = @central.call_front(:voice, [])[0].to_s
          forget_own_sound(line)
          spoken = line.start_with?("<voice:done") || line.start_with?("<voice:cut")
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
          @state[:last_tap] = nil
          reply = @engine.unlocked { v.respond(text, heard) }
          record(:chat, last_heard: text)
          if reply
            @engine.reply_handlers.each { |h| h.call(self, reply) }
            tell(reply) if speak
          elsif speak
            tell(THINKING)
          end
          reply
        end
      end

      def hear
        with_ear { next_utterance(LISTEN_LIMIT_MS) }
      end

      def listen
        @engine.linked do
          blocks = hear
          text = blocks && transcribed(blocks)
          record(:listen, last_heard: text) if text
          text
        end
      end

      def converse
        return 0 if @hearing
        with_ear do
          turns = 0
          while (blocks = next_utterance(CONVERSATION_END_MS))
            text = transcribed(blocks)
            next unless text
            chat(text)
            turns += 1
          end
          record(:talk)
          turns
        end
      end

      def photo(quality = PHOTO_QUALITY)
        @engine.linked do
          running = !@central.call_front(:camera, [])[0].to_s.start_with?("<camera:off")
          raise DeviceError, "the robot has no camera" unless @central.call_front(:camera_shoot, [quality])
          jpeg = developed(photo_size)
          @central.call_front(:camera_stop, []) unless running
          record(:photo)
          jpeg
        end
      end

      def look(speak: true)
        v = voice
        @engine.linked do
          jpeg = photo
          seen = @engine.unlocked { v.see(jpeg) } || NOTHING_SEEN
          chat("（自分のカメラで前を見た。#{seen}）見えたものについて、ひとこと話して", speak: speak)
        end
      end

      def watch(seconds)
        done = @engine.linked do
          seconds ? @central.call_front(:camera_start, [seconds]) : @central.call_front(:camera_stop, [])
        end
        record(:watch)
        done
      end

      def remote(msg, *args)
        lines = @engine.linked { @central.call_front(msg.to_sym, args) }
        record(:remote)
        lines
      end

      private

      def voice
        raise ArgumentError, "no voice: chat needs respond" unless @voice
        @voice
      end

      def with_ear
        @engine.linked do
          raise DeviceError, "the robot cannot listen" unless @central.call_front(:hear_open, [])
          @hearing = Hearing.new
          begin
            yield
          ensure
            @hearing = nil
            @central.call_front(:hear_stop, []) if @central.connected?
          end
        end
      end

      def next_utterance(limit_ms)
        waited = 0
        until @hearing.done?
          return nil if waited >= limit_ms + (@hearing.begun? ? UTTERANCE_LIMIT_MS : 0)
          @engine.unlocked { sleep_ms HEAR_POLL_MS }
          waited += HEAR_POLL_MS
          overhear
        end
        @hearing.take
      end

      def overhear
        while (part = @central.call_front(:hear_read, [HEAR_PART])).bytesize > 0
          @hearing.feed(part)
          break if part.bytesize < HEAR_PART
        end
      end

      def transcribed(blocks)
        v = voice
        text = @engine.unlocked { v.transcribe(blocks) }.to_s
        @log.call("heard #{blocks.bytesize / Hearing::BLOCK} blocks: #{text}")
        text.empty? ? nil : text
      end

      def forget_own_sound(line)
        @hearing.forget if @hearing && !(line.start_with?("<voice:cut") || line.include?("cut:1"))
      end

      def photo_size
        waited = 0
        while (size = @central.call_front(:camera_size, [])) == 0
          raise TimeoutError, "the photo did not end" if waited >= PHOTO_LIMIT_MS
          @engine.unlocked { sleep_ms PHOTO_POLL_MS }
          waited += PHOTO_POLL_MS
        end
        return size if size > 0
        raise DeviceError, "no photo: #{@central.call_front(:camera, [])[0].to_s.chomp}"
      end

      def developed(size)
        jpeg = ""
        while jpeg.bytesize < size
          part = @central.call_front(:camera_part, [jpeg.bytesize])
          raise DeviceError, "no photo: it ended at #{jpeg.bytesize} of #{size} bytes" if part.empty?
          jpeg << part
          @engine.unlocked { sleep_ms STREAM_YIELD_MS }
        end
        jpeg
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
        return room if room >= 0
        raise DeviceError, "the robot closed the stream" unless @central.call_front(:stream, [])[0].to_s.include?("cut:1")
        @stopped = true
        0
      end

      def wait_until_quiet
        waited = 0
        while @central.sounding?
          raise TimeoutError, "sound did not end" if waited >= SOUND_LIMIT_MS
          @engine.unlocked { sleep_ms SOUND_POLL_MS }
          waited += SOUND_POLL_MS
          overhear if @hearing
        end
        overhear if @hearing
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
