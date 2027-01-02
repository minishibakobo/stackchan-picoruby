class HearingTest < Picotest::Test
  Hearing = StackChan::Controller::Hearing

  def block(flags, mark = 0) = [0, 0, mark, flags].pack("C4") + "\0" * 128
  def quiet(n) = block(0) * n
  def speech(n, mark = 7) = block(1, mark) * n
  def own(n) = block(2) * n

  def feed(*parts)
    hearing = Hearing.new
    parts.each { |part| hearing.feed(part) }
    hearing
  end

  def test_silence_is_no_utterance
    assert_false feed(quiet(100)).done?
    assert_false feed(quiet(100)).begun?
  end

  def test_speech_then_a_pause_is_an_utterance_with_what_came_just_before_it
    hearing = feed(quiet(50), speech(30), quiet(10))
    assert_true hearing.begun?
    assert_false hearing.done?
    hearing.feed(quiet(12))
    assert_true hearing.done?
    assert_equal 12 + 30 + 22, hearing.blocks.bytesize / 132
  end

  def test_a_click_is_no_utterance
    assert_false feed(quiet(20), speech(2), quiet(60)).begun?
  end

  def test_a_short_pause_does_not_end_it
    hearing = feed(speech(20), quiet(15), speech(20), quiet(15))
    assert_false hearing.done?
  end

  def test_an_utterance_ends_after_fifteen_seconds
    assert_true feed(speech(470)).done?
  end

  def test_the_robots_own_sound_alone_is_no_utterance
    assert_false feed(own(200)).begun?
  end

  def test_what_comes_after_the_end_is_kept_for_the_next_one
    hearing = feed(speech(20) + quiet(22) + speech(5, 9))
    assert_true hearing.done?
    first = hearing.take
    assert_equal 42, first.bytesize / 132
    assert_true hearing.begun?
    hearing.feed(speech(10, 9) + quiet(22))
    assert_equal 37, hearing.take.bytesize / 132
  end

  def test_wav_holds_every_block_as_8_khz_pcm
    wav = Hearing.wav(block(1) * 3)
    assert_equal "RIFF", wav.byteslice(0, 4)
    assert_equal 44 + 3 * 512, wav.bytesize
    assert_equal [8000], wav.byteslice(24, 4).unpack("V")
    assert_equal StackChan::Controller::Adpcm.decode(block(1)), wav.byteslice(44 + 512, 512)
  end

  def test_forget_starts_anew
    hearing = feed(speech(20))
    hearing.forget
    assert_false hearing.begun?
    assert_equal "", hearing.take
  end

  def test_an_utterance_begins_with_four_of_the_last_six_blocks
    assert_false feed(speech(3)).begun?
    assert_true feed(speech(4)).begun?
    assert_true feed(speech(2), quiet(2), speech(2)).begun?
    assert_false feed(speech(2), quiet(3), speech(2)).begun?
  end

  def test_a_pause_right_after_the_beginning_is_22_blocks_long
    hearing = feed(speech(4), quiet(21))
    assert_false hearing.done?
    hearing.feed(quiet(1))
    assert_true hearing.done?
  end

  def test_the_head_of_the_wav_file_names_its_sizes_and_its_rate
    wav = Hearing.wav(block(1) * 2)
    assert_equal "RIFF" + [36 + 1024].pack("V") + "WAVE", wav.byteslice(0, 12)
    assert_equal ["fmt ", 16, 1, 1, 8000, 16_000, 2, 16], [wav.byteslice(12, 4), *wav.byteslice(16, 20).unpack("VvvVVvv")]
    assert_equal "data" + [1024].pack("V"), wav.byteslice(36, 8)
  end
end

class ConversationTest < Picotest::Test
  class EarVoice
    attr_reader :heard, :asked
    attr_accessor :texts

    def initialize
      @heard = []
      @asked = []
      @texts = ["こんにちは"]
    end

    def transcribe(blocks)
      @heard << blocks.bytesize / 132
      @texts.shift
    end

    def respond(text, _state)
      @asked << text
      "返事#{@asked.size}"
    end
  end

  TalkApp = StackChan.controller do |c|
    c.action(:listen) { |s, _a| "heard=#{s.listen || '(nothing)'}" }
    c.action(:talk) { |s, _a| "OK talk=#{s.converse}" }
    c.action(:tell) { |s, a| s.tell(a.text) ? "OK tell" : "NG tell" }
    c.action(:face) { |s, a| s.face(a[0].to_sym) }
    c.on_tap { |s, _x, _y| s.converse }
  end


  def block(flags) = [0, 0, 0, flags].pack("C4") + "\0" * 128
  def utterance = block(1) * 20 + block(0) * 22

  def setup
    FakeClock.reset(0)
    @radio = FakeRobotRadio.new
    @voice = EarVoice.new
    @logs = []
    central = StackChan::Controller::Central.new(name_prefix: "StackChan", radio: @radio, log_fn: ->(_line) {})
    @daemon = TalkApp.wire(central: central, voice: @voice, clock: -> { FakeClock.now }, log: ->(line) { @logs << line },
                       out: ->(_line) {})
    @ear = @radio.ear
  end

  def test_listen_answers_what_was_said_and_shuts_the_ear
    @ear.hears(utterance)
    assert_equal "heard=こんにちは", @daemon.act(:listen, [])[:out]
    assert_equal [42], @voice.heard
    assert_equal [:open, :stop], @ear.calls
  end

  def test_listen_gives_up_after_silence
    assert_equal "heard=(nothing)", @daemon.act(:listen, [])[:out]
    assert_true FakeClock.now >= 15_000
    assert_equal [:open, :stop], @ear.calls
  end

  def test_listen_ends_when_the_ear_falls_silent_in_the_middle_of_an_utterance
    @ear.hears(block(1) * 20)
    assert_equal "heard=(nothing)", @daemon.act(:listen, [])[:out]
    assert_true FakeClock.now >= 30_000
    assert_equal [:open, :stop], @ear.calls
  end

  def test_a_robot_that_cannot_listen_is_an_error
    @ear.deaf = true
    assert_equal :error, @daemon.act(:listen, [])[:status]
  end

  def test_talk_answers_every_utterance_until_nobody_speaks
    @voice.texts = ["おはよう", "またね"]
    @ear.reads_before_answer = 1
    @ear.hears(utterance)
    @ear.after_say = -> { @ear.hears(utterance) if StackchanVoice.said.size == 1 }
    assert_equal "OK talk=2", @daemon.act(:talk, [])[:out]
    assert_equal ["おはよう", "またね"], @voice.asked
    assert_equal ["返事1", "返事2"], StackchanVoice.said
    assert_equal [:open, :stop], @ear.calls
  end

  def test_words_nobody_could_read_are_not_answered
    @voice.texts = ["", "はい"]
    @ear.hears(utterance + utterance)
    @daemon.act(:talk, [])
    assert_equal ["はい"], @voice.asked
  end

  def test_an_answer_someone_talks_over_is_not_said_again_and_what_they_said_is_heard
    @voice.texts = ["おはよう", "ちょっと待って"]
    StackchanVoice.result = StackchanVoice::CUT
    @ear.hears(utterance)
    @ear.after_say = lambda do
      StackchanVoice.result = StackchanVoice::DONE
      @ear.hears(block(3) * 15 + block(1) * 10 + block(0) * 22) if StackchanVoice.said.size == 1
    end
    @daemon.act(:talk, [])
    assert_equal ["おはよう", "ちょっと待って"], @voice.asked
    assert_equal ["返事1", "返事2"], StackchanVoice.said
    assert_equal [], StackchanStream.played
  end

  def test_what_was_left_of_the_robots_own_answer_is_forgotten
    @voice.texts = ["おはよう"]
    @ear.hears(utterance)
    @ear.after_say = -> { @ear.hears(block(3) * 6) }
    @daemon.act(:talk, [])
    assert_equal ["おはよう"], @voice.asked
  end

  def test_the_ear_shuts_when_the_model_fails
    @voice.texts = nil
    @ear.hears(utterance)
    assert_equal :error, @daemon.act(:talk, [])[:status]
    assert_equal [:open, :stop], @ear.calls
  end

  def test_tell_counts_an_answer_that_was_cut_as_said
    StackchanVoice.result = StackchanVoice::CUT
    assert_equal "OK tell", @daemon.act(:tell, ["やあ"])[:out]
  end

  def test_a_stream_someone_talks_over_ends_without_an_error
    session = @daemon.session
    sent = 0
    session.stream do |at|
      sent += 1
      StackchanStream.talk_over if sent == 3
      at < 100_000 ? "\x7f" * 4096 : ""
    end
    assert_true sent <= 4
    assert_equal 1, StackchanStream.played.size
  end

  def test_a_tap_from_before_the_last_command_ended_starts_no_conversation
    @ear.hears(utterance)
    link = @daemon.instance_variable_get(:@link)
    @daemon.act(:face, ["joy"])
    link.touches.push([[10, 20], FakeClock.now])
    FakeClock.sleep(3_001)
    @daemon.tick
    assert_equal [], @voice.asked
    assert_equal "10,20", @daemon.session.state[:last_tap]
    assert_equal({ tap: [10, 20] }, @daemon.poll_touch)
  end

  def test_a_tap_starts_a_conversation
    @ear.hears(utterance)
    @daemon.act(:face, ["joy"])
    @radio.touch([10, 20])
    12.times do
      sleep_ms 250
      @daemon.tick
    end
    assert_equal ["こんにちは"], @voice.asked
  end

  def polls
    FakeClock.sleeps.select { |ms| ms == 250 }.size
  end

  def test_what_was_said_is_logged_and_remembered
    @ear.hears(utterance)
    @daemon.act(:listen, [])
    assert_equal ["heard 42 blocks: こんにちは"], @logs
    assert_equal ["こんにちは", "listen"], [@daemon.session.state[:last_heard], @daemon.session.state[:last_action]]
  end

  def test_nothing_heard_leaves_the_state_alone
    @daemon.act(:listen, [])
    assert_nil @daemon.session.state[:last_action]
    assert_equal 60, polls
  end

  def test_everything_in_the_ear_is_read_at_once
    @ear.hears(utterance)
    @daemon.act(:listen, [])
    assert_equal 1, polls
  end

  def test_an_utterance_that_began_gets_16_seconds_more
    @ear.hears(block(1) * 20)
    @daemon.act(:listen, [])
    assert_equal 124, polls
  end

  def test_a_conversation_ends_after_20_seconds_of_silence
    assert_equal "OK talk=0", @daemon.act(:talk, [])[:out]
    assert_equal 80, polls
    assert_equal "talk", @daemon.session.state[:last_action]
  end

  def test_a_whole_answer_of_the_robot_in_its_own_ear_is_forgotten
    @voice.texts = ["おはよう", "自分の声"]
    @ear.hears(utterance)
    @ear.after_say = -> { @ear.hears(block(3) * 15 + block(0) * 22) if StackchanVoice.said.size == 1 }
    @daemon.act(:talk, [])
    assert_equal ["おはよう"], @voice.asked
  end

  def while_listening
    session = @daemon.session
    session.__send__(:with_ear) { yield session }
  end

  def heard_after_a_stream
    while_listening do |session|
      @ear.hears(utterance)
      session.stream do |at|
        StackchanStream.talk_over if at > 0
        at == 0 || !@cuts ? (at < 800 ? "\x7f" * 400 : "") : "\x7f" * 400
      end
      session.__send__(:next_utterance, 1_000)
    end
  end

  def test_a_stream_of_its_own_is_forgotten_and_what_cut_it_is_kept
    StackchanStream.define_singleton_method(:talk_over) { nil }
    assert_nil heard_after_a_stream
    StackchanStream.define_singleton_method(:talk_over) { @cut = 1; over }
    @cuts = true
    assert_equal 42, heard_after_a_stream.bytesize / 132
  end

  def test_a_conversation_inside_a_conversation_is_none
    assert_equal 0, while_listening { |session| session.converse }
    assert_equal [:open, :stop], @ear.calls
  end

  def test_the_ear_is_left_alone_while_the_robot_speaks_without_listening
    asked = []
    left = 3
    StackchanVoice.result = StackchanVoice::WORKING
    @radio.define_singleton_method(:before_drx_write) do |value|
      asked << :hear if value.include?("hear_") || value.include?("stream")
      left -= 1 if value.include?("sounding")
      StackchanVoice.state = StackchanVoice::DONE if left == 0
      :continue
    end
    assert_equal "OK tell", @daemon.act(:tell, ["やあ"])[:out]
    assert_equal [0, []], [left, asked]
  end

  def test_a_stream_without_listening_does_not_ask_what_cut_it
    asked = []
    @daemon.instance_variable_get(:@ble).define_singleton_method(:call_front) { |name, args| asked << name; super(name, args) }
    @daemon.session.stream { |at| at == 0 ? "\x7f" * 400 : "" }
    assert_equal [:about], asked
  end
end
