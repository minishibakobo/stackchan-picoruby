class SessionTest < Picotest::Test
  TICK_MS = 250
  AUDIO = "\x7f" * 400

  class StubVoice
    attr_accessor :token, :during_respond
    attr_reader :respond_calls, :token_sizes

    def initialize(reply: "hello")
      @reply = reply
      @respond_calls = 0
      @token_sizes = []
      @token = nil
      @during_respond = nil
    end

    def music(path, at, count)
      path.byteslice(at, count).to_s
    end

    def respond(_text, _state)
      @respond_calls += 1
      @token_sizes << [:respond, @token.size]
      hook = @during_respond
      hook.call if hook
      @reply
    end
  end

  class PlayLoggingRemote < LoggingRemote
    def stream_open(text = nil)
      @log << "stream_open"
      super
    end
  end

  class PlayLoggingRadio < FakeRobotRadio
    def initialize
      super
      @remote = PlayLoggingRemote.new(@dispatcher, speaker: @speaker, head: @head, log: @rx_frames)
      @responder = DRbBle::Responder.new(@remote, allow: @remote.exposed)
    end
  end

  def build(hold: 10_000, voice: StubVoice.new, radio: FakeRobotRadio)
    FakeClock.reset(0)
    @logs = []
    log = ->(line) { @logs << line }
    @radio = radio.new
    @central = StackChan::Controller::Central.new(name_prefix: "StackChan", radio: @radio, log_fn: ->(line) {})
    @link = StackChan::Controller::Link.new(central: @central, clock: -> { FakeClock.now }, hold: hold, log: log)
    @voice = voice
    @daemon = StackChan::Controller::Daemon.new(link: @link, central: @central, voice: voice,
                                                clock: -> { FakeClock.now }, log: log, actions: verbs)
    voice.token = token if voice
  end

  def verbs
    StackChan.controller do |c|
      c.action(:face) { |s, a| s.face(a[0].to_sym); "OK face=#{a[0]}" }
      c.action(:tell) { |s, a| s.tell(a[0]) }
      c.action(:play) { |s, a| s.play(a[0], a[1]) }
      c.action(:stop) { |s, _a| s.stop }
      c.action(:chat, flags: ["no-speak"]) { |s, a| s.chat(a[0], speak: !a.flag?("no-speak")) }
    end.declared
  end

  def setup
    build
  end

  def face(name)
    @daemon.act(:face, [name])
  end

  def play(title)
    @daemon.act(:play, [AUDIO, title])
  end

  def chat(text, speak:)
    @daemon.act(:chat, speak ? [text] : ["--no-speak", text])
  end

  def token
    @daemon.instance_variable_get(:@token)
  end

  def tick
    sleep_ms TICK_MS
    @daemon.tick
  end

  def tick_until(t)
    tick while FakeClock.now < t
  end

  def test_a_touch_while_held_reaches_on_touch_and_poll_touch_after_the_next_keepalive
    seen = []
    @daemon.on_touch { |_s, zone| seen << zone }
    face("joy")
    @radio.touch(1)
    tick_until(FakeClock.now + 1_000)
    assert_equal [:right], seen
    assert_equal({ zone: 1, name: :right }, @daemon.poll_touch)
  end

  def test_a_tap_reaches_on_tap_only_and_a_head_touch_reaches_on_touch_only
    zones = []
    taps = []
    @daemon.on_touch { |_s, zone| zones << zone }
    @daemon.on_tap { |_s, x, y| taps << [x, y] }
    face("joy")
    @radio.touch([10, 20])
    @radio.touch(1)
    tick_until(FakeClock.now + 1_000)
    assert_equal [:right], zones
    assert_equal [[10, 20]], taps
    assert_equal({ tap: [10, 20] }, @daemon.poll_touch)
    assert_equal({ zone: 1, name: :right }, @daemon.poll_touch)
  end

  def test_a_tap_is_told_to_the_next_chat_once
    face("joy")
    @radio.touch([10, 20])
    tick_until(FakeClock.now + 1_000)
    assert_equal "10,20", @daemon.session.state[:last_tap]
    chat("やあ", speak: false)
    assert_nil @daemon.session.state[:last_tap]
  end

  def test_a_touch_queued_by_the_keepalive_is_delivered_by_the_next_action
    seen = []
    @daemon.on_touch { |_s, zone| seen << zone }
    face("joy")
    @radio.touch(2)
    tick_until(FakeClock.now + 1_000)
    face("sad")
    assert_equal [:left], seen
  end

  def test_a_touch_handler_that_sends_a_face_writes_it_without_deadlock
    @daemon.on_touch { |s, _zone| s.face(:joy) }
    face("neutral")
    @radio.touch(0)
    tick_until(FakeClock.now + 1_000)
    assert_equal [{ "F" => 0 }, { "F" => 2 }], @radio.rx_frames
    assert_equal 1, token.size
  end

  def test_a_raising_on_touch_handler_is_followed_by_a_later_keepalive_that_still_delivers_the_next_touch
    calls = 0
    seen = []
    @daemon.on_touch do |_s, zone|
      calls += 1
      raise "boom" if calls == 1
      seen << zone
    end
    face("neutral")
    @radio.touch(0)
    tick_until(FakeClock.now + 1_000)
    @radio.touch(2)
    tick_until(FakeClock.now + 1_000)
    assert_equal [:left], seen
    assert_true @logs.include?("on_touch RuntimeError: boom")
    assert_equal 1, token.size
  end

  def test_a_touch_handler_is_never_entered_again_while_it_runs
    depth = 0
    deepest = 0
    seen = []
    @daemon.on_touch do |s, zone|
      depth += 1
      deepest = depth if depth > deepest
      seen << zone
      s.chat("hi", speak: false) if zone == :back
      depth -= 1
    end
    @voice.during_respond = lambda do
      @radio.touch(1)
      tick_until(FakeClock.now + 1_000)
      face("sad")
    end
    face("neutral")
    @radio.touch(0)
    tick_until(FakeClock.now + 1_000)
    assert_equal [:back, :right], seen
    assert_equal 1, deepest
  end

  def test_on_reply_sees_the_reply_before_say_streams
    seen = []
    @daemon.on_reply { |_s, text| seen << [text, @radio.rx_frames.dup] }
    face("neutral")
    assert_equal "hello", chat("hi", speak: true)[:out]
    assert_equal [["hello", [{ "F" => 0 }]]], seen
    assert_equal [{ "F" => 0 }, { "text" => "hello" }], @radio.rx_frames
  end

  def test_chat_without_on_reply_sends_no_text_frame
    face("neutral")
    assert_equal "hello", chat("hi", speak: false)[:out]
    assert_equal [{ "F" => 0 }], @radio.rx_frames
  end

  def test_respond_runs_once_with_the_token_handed_back
    chat("hi", speak: false)
    assert_equal 1, @voice.respond_calls
    assert_equal [[:respond, 1]], @voice.token_sizes
    assert_equal 1, token.size
  end

  def test_every_runs_at_one_second_steps_only_while_held
    runs = []
    @daemon.every(1000) do |s|
      runs << FakeClock.now
      s.face(:joy)
    end
    tick_until(5_000)
    assert_equal [], runs
    face("neutral")
    t0 = FakeClock.now
    tick_until(t0 + 30_000)
    assert_equal :quiet, @link.state
    assert_true runs.size >= 8
    i = 1
    while i < runs.size
      assert_equal 1000, runs[i] - runs[i - 1]
      i += 1
    end
    assert_true runs.last < t0 + 10_000
    assert_equal 1, @radio.connect_and_discover_calls
  end

  def test_poll_touch_while_quiet_is_released_and_does_not_connect
    assert_equal({ released: true }, @daemon.poll_touch)
    face("neutral")
    tick_until(FakeClock.now + 10_000)
    assert_equal :quiet, @link.state
    assert_equal({ released: true }, @daemon.poll_touch)
    assert_equal 1, @radio.connect_and_discover_calls
  end

  def test_poll_touch_while_held_keeps_the_hold
    face("neutral")
    t0 = FakeClock.now
    tick_until(t0 + 9_000)
    assert_nil @daemon.poll_touch
    tick_until(t0 + 15_000)
    assert_equal :held, @link.state
  end

  def test_play_streams_the_sound_and_waits_until_it_has_sounded
    face("neutral")
    StackchanStream.hold
    polls = 0
    held = -> { polls += 1; StackchanStream.release if polls == 3 }
    @radio.define_singleton_method(:before_drx_write) { |value| held.call if value.include?("sounding"); :continue }
    assert_equal "OK play=hello", play("hello")[:out]
    assert_equal 3, polls
    assert_equal FakeRobotRadio.streamed(AUDIO), StackchanStream.played
  end

  def test_a_sound_longer_than_the_ring_waits_for_room_and_loses_nothing
    face("neutral")
    StackchanStream.stall
    asked = 0
    @radio.define_singleton_method(:before_drx_write) do |value|
      asked += 1 if value.include?("stream_push")
      StackchanStream.drain if asked % 25 == 0
      :continue
    end
    clip = "\x7f\x20" * 60_000
    assert_equal "OK play=曲", @daemon.act(:play, [clip, "曲"])[:out]
    assert_equal FakeRobotRadio.streamed(clip), StackchanStream.played
  end

  def test_a_stop_ends_the_sound_that_is_being_sent
    face("neutral")
    StackchanStream.stall
    daemon = @daemon
    answers = []
    playing = Task.new(name: "play") { answers << daemon.act(:play, ["\x7f" * 200_000, "曲"]) }
    i = 0
    while i < 400
      Task.pass
      i += 1
    end
    assert_equal true, @daemon.act(:stop, [])[:out]
    playing.join
    assert_equal "OK play=曲", answers[0][:out]
    assert_equal 1, StackchanStream.stops
    assert_true StackchanStream.played[0].bytesize < 100_000
    assert_equal "OK play=hello", play("hello")[:out]
  end

  def test_a_stop_with_nothing_playing_answers_false
    face("neutral")
    assert_equal false, @daemon.act(:stop, [])[:out]
  end

  def test_a_speaker_that_stays_in_use_is_an_error
    face("neutral")
    StackchanStream.open
    assert_equal({ status: :error, out: nil, message: "the speaker is in use" }, play("hello"))
    assert_equal 1, token.size
  end

  def test_tell_has_the_robot_speak_by_itself
    face("neutral")
    assert_equal true, @daemon.act(:tell, ["やあ"])[:out]
    assert_equal ["やあ"], StackchanVoice.said
    assert_equal [], StackchanStream.played
    assert_equal [], @voice.token_sizes
  end

  def test_a_reply_is_spoken_by_the_robot_itself
    chat("hi", speak: true)
    assert_equal ["hello"], StackchanVoice.said
    assert_equal [], StackchanStream.played
  end

  def test_a_reply_the_robot_failed_to_speak_gets_no_other_voice
    build
    StackchanVoice.result = StackchanVoice::FAILED
    assert_equal "hello", chat("hi", speak: true)[:out]
    assert_equal [], StackchanStream.played
  end

  def test_no_reply_is_told_as_thinking
    build(voice: StubVoice.new(reply: nil))
    chat("hi", speak: true)
    assert_equal [StackChan::Controller::Session::THINKING], StackchanVoice.said
  end

  def test_play_hands_its_title_to_the_robot_with_the_clip
    build(radio: PlayLoggingRadio)
    face("neutral")
    play("hello")
    assert_equal [{ "F" => 0 }, "stream_open", { "text" => "hello" }], @radio.rx_frames
  end

  def test_a_handler_whose_link_is_replaced_while_it_waits_for_the_voice_stops_writing
    runs = 0
    @daemon.every(1000) do |s|
      runs += 1
      if runs == 1
        s.face(:sad)
        s.chat("x", speak: false)
      end
    end
    @voice.during_respond = lambda do
      @radio.drop_link(event: true)
      face("joy")
    end
    face("neutral")
    t0 = FakeClock.now
    tick_until(t0 + 1_500)
    assert_equal 1, runs
    assert_equal [{ "F" => 0 }, { "F" => 4 }, { "F" => 2 }], @radio.rx_frames
    assert_equal [], @radio.writes_after_drop
    assert_equal 2, @radio.connect_and_discover_calls
    assert_true @logs.any? { |l| l.start_with?("every StackChan::Controller::LinkChanged") }
  end

  def test_a_chat_whose_link_goes_busy_while_the_voice_thinks_is_an_error_and_stays_busy
    face("neutral")
    @voice.during_respond = lambda do
      @radio.drop_link(event: true)
      @radio.advertising = false
      face("joy")
    end
    assert_equal({ status: :error, out: nil, message: "link changed while the token was handed back" }, chat("hi", speak: false))
    assert_equal :busy, @link.state
    assert_equal 1, token.size
  end

  def test_a_chat_whose_link_is_lost_while_the_voice_thinks_is_an_error_and_stays_released
    face("neutral")
    @voice.during_respond = lambda do
      @radio.drop_link(event: true)
      tick
    end
    assert_equal({ status: :error, out: nil, message: "link changed while the token was handed back" }, chat("hi", speak: false))
    assert_equal :released, @link.state
    assert_equal 1, token.size
  end

  def test_ticks_while_the_voice_thinks_keep_the_link_alive_and_hold_back_handlers
    seen = []
    runs = 0
    @daemon.on_touch { |_s, zone| seen << zone }
    @daemon.every(1000) { |_s| runs += 1 }
    face("neutral")
    t0 = FakeClock.now
    during = nil
    @voice.during_respond = lambda do
      @radio.touch(1)
      tick_until(t0 + 2_000)
      during = [seen.dup, runs, @link.state, @radio.touches_calls]
    end
    chat("hi", speak: false)
    assert_equal [[], 0, :held, 2], during
    assert_equal [:right], seen
  end

  def test_a_loss_clears_touches_nobody_polled
    face("neutral")
    @radio.touch(1)
    tick_until(FakeClock.now + 1_000)
    @radio.drop_link(event: true)
    tick
    assert_equal :released, @link.state
    face("joy")
    assert_nil @daemon.poll_touch
  end

  def test_touches_nobody_polls_are_capped
    face("neutral")
    i = 0
    while i < 100
      @radio.touch(i % 3)
      i += 1
    end
    tick_until(FakeClock.now + 1_000)
    polled = 0
    polled += 1 while @daemon.poll_touch
    assert_equal StackChan::Controller::Daemon::LISTEN_CAP, polled
  end

  def test_a_touch_handler_raising_a_script_error_still_hands_back_the_token
    @daemon.on_touch { |_s, _zone| raise NotImplementedError, "nope" }
    face("neutral")
    @radio.touch(0)
    assert_raise(NotImplementedError) { tick_until(FakeClock.now + 1_000) }
    assert_equal 1, token.size
    assert_equal "OK face=sad", face("sad")[:out]
  end

  def test_chat_without_a_voice_is_an_error
    build(voice: nil)
    assert_equal :error, chat("hello", speak: true)[:status]
    assert_equal 1, token.size
  end

  def test_only_the_last_sixteen_touches_nobody_polled_are_kept
    face("neutral")
    @radio.touch([0, 0])
    tick_until(FakeClock.now + 1_000)
    16.times { |i| @radio.touch([i + 1, 0]) }
    tick_until(FakeClock.now + 1_000)
    polled = []
    while (event = @daemon.poll_touch)
      polled << event[:tap][0]
    end
    assert_equal (1..16).to_a, polled
  end

  def test_a_tap_is_answered_up_to_three_seconds_after_it_came
    taps = []
    @daemon.on_tap { |_s, x, _y| taps << x }
    face("joy")
    FakeClock.reset(10_000)
    @link.touches << [[1, 0], 7_000] << [[2, 0], 6_999] << [[3, 0], 9_000]
    @daemon.tick
    assert_equal [1, 3], taps
  end

  def handled(error, drop: false)
    build
    @daemon.on_touch do |_s, _zone|
      @radio.drop_link(event: true) if drop
      @central.drain
      raise error, "why"
    end
    face("joy")
    @logs.clear
    @radio.touch(1)
    tick_until(FakeClock.now + 1_000)
    [@link.state, @logs]
  end

  def test_what_went_wrong_in_a_handler_is_logged_and_only_a_lost_link_is_released
    c = StackChan::Controller
    assert_equal [:released, ["on_touch StackChan::Controller::ConnectionError: why"]], handled(c::ConnectionError)
    assert_equal [:held, ["on_touch StackChan::Controller::TimeoutError: why"]], handled(c::TimeoutError)
    assert_equal [:released, ["on_touch StackChan::Controller::TimeoutError: why"]], handled(c::TimeoutError, drop: true)
    assert_equal [:held, ["on_touch IOError: why"]], handled(IOError)
  end

  def test_a_remote_call_to_a_busy_robot_is_busy_and_a_failed_one_is_logged
    @radio.advertising = false
    assert_equal({ status: :busy, out: nil, message: StackChan::Controller::Link::BUSY_MESSAGE }, @daemon.remote(:pace))
    @radio.advertising = true
    @logs.clear
    result = @daemon.remote(:nothing_like_it)
    assert_equal :error, result[:status]
    assert_equal ["remote nothing_like_it RuntimeError: #{result[:message]}"], @logs
  end

  def test_a_call_made_while_the_token_was_handed_back_takes_it_again
    sizes = []
    @daemon.linked do
      sizes << token.size
      @daemon.unlocked { sizes << token.size; @daemon.linked { sizes << token.size } }
      sizes << token.size
    end
    assert_equal [0, 1, 0, 0], sizes
  end

  def test_every_call_is_the_last_action
    face("neutral")
    s = @daemon.session
    calls = { amp_volume: -> { s.amp_volume(-3) }, face: -> { s.face(:joy) }, led: -> { s.led(:both, :red) },
              servo: -> { s.servo(yaw_left: 10) }, torque: -> { s.torque(true) }, selftest: -> { s.selftest },
              tell: -> { s.tell("やあ") }, play: -> { s.play("abcd") }, stop: -> { s.stop }, chat: -> { s.chat("hi", speak: false) },
              watch: -> { s.watch(5) }, remote: -> { s.remote(:pace) } }
    assert_equal calls.keys.map(&:to_s), calls.values.map { |call| call.call; s.state[:last_action] }
    assert_equal ["joy", "やあ", "hi"], [s.state[:last_face], s.state[:last_say], s.state[:last_heard]]
  end

  def test_half_a_position_is_unknown
    face("neutral")
    [:@yaw, :@pitch].each do |axis|
      build
      @radio.instance_variable_get(axis).define_singleton_method(:read_pos) { nil }
      raised = nil
      begin
        @daemon.session.read_pos
      rescue StackChan::Controller::DeviceError => e
        raised = e.message
      end
      assert_equal "device returned unknown raw position", raised
    end
  end

  def test_an_answer_that_was_not_spoken_is_logged_and_not_remembered
    face("neutral")
    StackchanVoice.result = StackchanVoice::FAILED
    assert_false @daemon.session.tell("やあ")
    assert_equal ["tell <voice:failed,error:>"], @logs
    assert_nil @daemon.session.state[:last_say]
    StackchanVoice.result = StackchanVoice::DONE
    assert_true @daemon.session.tell("はい")
    assert_equal ["tell <voice:failed,error:>"], @logs
  end

  def test_without_a_voice_the_chat_says_what_it_needs
    build(voice: nil)
    assert_equal "no voice: chat needs respond", chat("hello", speak: true)[:message]
  end

  def sleeps_of(ms)
    FakeClock.sleeps.select { |slept| slept == ms }.size
  end

  def test_a_speaker_in_use_is_asked_for_15_seconds
    face("neutral")
    StackchanStream.open
    FakeClock.sleeps.clear
    play("hello")
    assert_equal 75, sleeps_of(200)
  end

  def test_a_speaker_that_gets_free_is_used
    face("neutral")
    StackchanStream.open
    FakeClock.sleeps.clear
    opens = 0
    @radio.define_singleton_method(:before_drx_write) do |value|
      if value.include?("stream_open")
        opens += 1
        StackchanStream.over if opens == 3
      end
      :continue
    end
    assert_equal :ok, play("hello")[:status]
    assert_equal 2, sleeps_of(200)
  end

  def test_a_sound_that_does_not_end_is_given_up_after_two_minutes
    face("neutral")
    StackchanStream.hold
    FakeClock.sleeps.clear
    assert_equal "sound did not end", play("hello")[:message]
    assert_equal 400, sleeps_of(300)
  end

  def pushes_during
    pushes = []
    room = nil
    @central.define_singleton_method(:stream_push) do |bytes|
      pushes << bytes.bytesize
      room ? room.call(pushes) : super(bytes)
    end
    room = yield(pushes)
    @daemon.session.stream { |at| at < 3 * 400 ? "\x7f" * 400 : "" }
    pushes
  end

  def test_room_is_asked_for_only_when_the_last_answer_left_too_little
    face("neutral")
    FakeClock.sleeps.clear
    assert_equal [0, 100, 100, 100], pushes_during { |_pushes| nil }
    assert_equal [10, 20], FakeClock.sleeps.uniq.sort
  end

  def test_room_for_exactly_one_part_is_enough
    face("neutral")
    assert_equal [0, 100, 100, 100], pushes_during { |_pushes| ->(_done) { 100 } }
    build
    face("neutral")
    assert_equal [0, 0, 100, 0, 100, 0, 100], pushes_during { |_pushes| ->(done) { [99, 100, 99, 100, 99, 100, 0][done.size - 1] } }
  end

  def test_a_stream_the_robot_closed_is_an_error
    face("neutral")
    @radio.define_singleton_method(:before_drx_write) { |value| StackchanStream.finish if value.include?("stream_push"); :continue }
    raised = nil
    begin
      @daemon.session.stream { |_at| "\x7f" * 400 }
    rescue StackChan::Controller::DeviceError => e
      raised = e.message
    end
    assert_equal "the robot closed the stream", raised
  end

  def test_a_stream_someone_talks_over_while_it_waits_for_room_just_ends
    face("neutral")
    StackchanStream.stall
    waits = 0
    @central.define_singleton_method(:stream_push) do |bytes|
      waits += 1 if bytes.empty?
      StackchanStream.talk_over if waits == 3
      super(bytes)
    end
    assert_nil @daemon.session.stream { |_at| "\x7f" * 8192 }
    assert_equal 1, StackchanStream.played.size
  end

  def test_the_volume_stops_at_both_ends_and_moves_by_3
    face("neutral")
    levels = [[-2, :up], [-3, :up], [-4, :up], [-95, :down], [-93, :down], [-92, :down]].map do |from, way|
      @radio.speaker.volume_db = from
      @daemon.session.amp_volume(way)
    end
    assert_equal [0, 0, -1, -96, -96, -95], levels
  end
end
