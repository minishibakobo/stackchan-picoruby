class MindTest < Picotest::Test
  class Capture
    attr_reader :out

    def initialize
      @out = ""
    end

    def write(s)
      @out += s
      s.bytesize
    end
  end

  class RecordingSession
    attr_reader :calls

    def initialize(reply: "やあ")
      @reply = reply
      @calls = []
    end

    def respond(prompt, timeout_ms:)
      @calls << [prompt, timeout_ms]
      @reply
    end
  end

  def setup
    FoundationModel::Session.reset
  end

  def mind_with(session)
    StackChan::Controller::Mind.new(timeout_ms: 5_000, session: session)
  end

  def respond_capturing(mind, prompt)
    saved = $stderr
    capture = Capture.new
    $stderr = capture
    begin
      reply = mind.respond(prompt, {})
    ensure
      $stderr = saved
    end
    [reply, capture.out]
  end

  def test_situation_lists_the_known_keys_in_order
    ctx = { last_face: "joy", last_say: "やあ", last_heard: "おはよう", last_action: "say" }
    want = "今の状況:\n- 今の表情: joy\n- 自分が直前に言ったこと: 「やあ」\n- 直前に相手から聞いた話: 「おはよう」"
    assert_equal want, StackChan::Controller::Mind.situation(ctx)
  end

  def test_situation_says_that_the_screen_was_tapped
    assert_equal "今の状況:\n- さっき、画面の顔を指でつつかれた", StackChan::Controller::Mind.situation({ last_tap: "10,20" })
  end

  def test_see_counts_the_faces_and_reads_the_text_and_keeps_no_picture
    Vision.reset
    Vision.finds(faces: [{ x: 0.1 }, { x: 0.5 }], text: "Ruby\nKaigi")
    assert_equal "人の顔が2つ見える。「Ruby Kaigi」という文字が見える", StackChan::Controller::Mind.new.see("jpeg bytes")
    path, bytes = Vision.seen[0]
    assert_equal "jpeg bytes", bytes
    assert_false File.exist?(path)
  end

  def test_see_shortens_a_long_text
    Vision.reset
    Vision.finds(text: "あ" * 200)
    assert_equal "「#{'あ' * 80}」という文字が見える", StackChan::Controller::Mind.new.see("j")
  end

  def test_see_is_nil_when_nothing_is_recognised_or_vision_fails
    Vision.reset
    assert_nil StackChan::Controller::Mind.new.see("j")
    Vision.finds(error: Vision::Error.new("no"))
    saved = $stderr
    $stderr = Class.new { def write(*) = nil }.new
    begin
      assert_nil StackChan::Controller::Mind.new.see("j")
    ensure
      $stderr = saved
    end
    assert_false File.exist?(Vision.seen.last[0])
  end

  def test_situation_is_empty_without_known_keys_or_a_hash
    assert_equal "", StackChan::Controller::Mind.situation({ last_action: "chat" })
    assert_equal "", StackChan::Controller::Mind.situation(nil)
  end

  def test_a_bare_prompt_goes_to_the_session_with_the_timeout
    session = RecordingSession.new(reply: "こんにちは！")
    assert_equal "こんにちは！", mind_with(session).respond("こんにちは")
    assert_equal [["こんにちは", 5_000]], session.calls
  end

  def test_the_context_becomes_a_situation_above_the_question
    session = RecordingSession.new
    mind_with(session).respond("元気？", { last_face: "joy", last_heard: "おはよう" })
    want = "今の状況:\n- 今の表情: joy\n- 直前に相手から聞いた話: 「おはよう」\n\n問いかけ: 元気？"
    assert_equal want, session.calls[0][0]
  end

  def test_a_context_without_known_keys_leaves_the_prompt_bare
    session = RecordingSession.new
    mind_with(session).respond("元気？", { last_action: "chat" })
    assert_equal "元気？", session.calls[0][0]
  end

  def test_building_a_mind_does_not_create_a_session
    StackChan::Controller::Mind.new(timeout_ms: 10_000)
    assert_equal [], FoundationModel::Session.instructions
  end

  def test_the_session_is_created_on_the_first_respond_with_the_persona_and_kept
    FoundationModel::Session.reply = "はーい"
    mind = StackChan::Controller::Mind.new(timeout_ms: 10_000)
    assert_equal "はーい", mind.respond("やあ")
    assert_equal "はーい", mind.respond("もう一度")
    assert_equal [StackChan::Controller::Mind::PERSONA], FoundationModel::Session.instructions
    assert_equal [["やあ", 10_000], ["もう一度", 10_000]], FoundationModel::Session.prompts
  end

  def test_a_mind_with_a_body_also_chooses_a_face
    FoundationModel::Session.choice = { "say" => "こんにちは", "face" => "joy" }
    mind = StackChan::Controller::Mind.new(timeout_ms: 10_000, body: true)
    assert_equal "こんにちは", mind.respond("やあ")
    assert_equal({ "say" => "こんにちは", "face" => "joy" }, mind.last_choice)
    mind_class = StackChan::Controller::Mind
    assert_equal [mind_class::PERSONA + mind_class::BODY_NOTE], FoundationModel::Session.instructions
    assert_equal [{ "say" => mind_class::SAY_FIELD, "face" => mind_class::FACES }],
                 FoundationModel::Session.fields
    assert_equal [["やあ", 10_000]], FoundationModel::Session.prompts
  end

  def test_an_empty_say_is_no_reply_and_a_failure_forgets_the_last_choice
    mind = StackChan::Controller::Mind.new(body: true)
    FoundationModel::Session.choice = { "say" => "", "face" => "sad" }
    assert_nil mind.respond("やあ")
    FoundationModel::Session.error = FoundationModel::GenerationError.new("guardrail")
    reply, _err = respond_capturing(mind, "やあ")
    assert_nil reply
    assert_nil mind.last_choice
  end

  class SureOf
    attr_reader :asked

    def initialize(face)
      @face = face
      @asked = []
    end

    def choose(text)
      @asked << text
      @face
    end
  end

  def test_a_mind_with_a_feeling_of_its_own_asks_the_session_for_words_alone
    FoundationModel::Session.reply = "やったね"
    feeling = SureOf.new("joy")
    mind = StackChan::Controller::Mind.new(timeout_ms: 10_000, body: true)
    mind.feel_with(feeling)
    assert_equal "やったね", mind.respond("やあ")
    assert_equal ["やったね"], feeling.asked
    assert_equal({ "say" => "やったね", "face" => "joy" }, mind.last_choice)
    assert_equal [StackChan::Controller::Mind::PERSONA], FoundationModel::Session.instructions
    assert_equal [["やあ", 10_000]], FoundationModel::Session.prompts
    assert_equal [], FoundationModel::Session.fields
  end

  def test_a_feeling_that_is_not_sure_leaves_the_face_out
    mind = StackChan::Controller::Mind.new(body: true)
    mind.feel_with(SureOf.new(nil))
    assert_equal "やあ", mind.respond("やあ")
    assert_equal({ "say" => "やあ" }, mind.last_choice)
  end

  def test_an_empty_say_is_not_felt
    FoundationModel::Session.reply = ""
    feeling = SureOf.new("joy")
    mind = StackChan::Controller::Mind.new(body: true)
    mind.feel_with(feeling)
    assert_nil mind.respond("やあ")
    assert_equal [], feeling.asked
    assert_nil mind.last_choice
  end

  class PressedWhileItThinks
    attr_accessor :mind

    def respond(_prompt, timeout_ms:)
      mind.feel_with(nil)
      "やあ"
    end
  end

  def test_a_feeling_taken_away_while_the_reply_is_made_still_picks_its_face
    thinking = PressedWhileItThinks.new
    mind = StackChan::Controller::Mind.new(body: true)
    mind.feel_with(SureOf.new("smile"))
    mind.instance_variable_set(:@session, thinking)
    thinking.mind = mind
    assert_equal "やあ", mind.respond("やあ")
    assert_equal({ "say" => "やあ", "face" => "smile" }, mind.last_choice)
  end

  def test_the_feeling_goes_back_to_the_session_with_new_instructions
    mind = StackChan::Controller::Mind.new(body: true)
    mind.feel_with(SureOf.new("sad"))
    mind.respond("やあ")
    mind.feel_with(nil)
    mind.respond("やあ")
    mind_class = StackChan::Controller::Mind
    assert_equal [mind_class::PERSONA, mind_class::PERSONA + mind_class::BODY_NOTE], FoundationModel::Session.instructions
    assert_equal "joy", mind.last_choice["face"]
  end

  def test_a_mind_without_a_body_keeps_no_choice
    mind = StackChan::Controller::Mind.new
    assert_equal "やあ", mind.respond("やあ")
    assert_nil mind.last_choice
    assert_equal [], FoundationModel::Session.fields
  end

  def test_a_failed_generation_answers_nil_and_writes_the_error_to_stderr
    [FoundationModel::GenerationError.new("guardrail"), FoundationModel::TimeoutError.new("no reply")].each do |error|
      FoundationModel::Session.error = error
      reply, err = respond_capturing(StackChan::Controller::Mind.new, "やあ")
      assert_nil reply
      assert_equal "[mind] respond error: #{error.class}: #{error.message}\n", err
    end
  end

  def test_correct_asks_a_fresh_session_with_the_correction_instructions_each_time
    FoundationModel::Session.reply = "リハーサル後"
    mind = StackChan::Controller::Mind.new(timeout_ms: 10_000, correct_timeout_ms: 4_000)
    assert_equal "リハーサル後", mind.correct("7ハーサル後")
    mind.correct("昼食")
    want = StackChan::Controller::Mind::CORRECT_INSTRUCTIONS
    assert_equal [want, want], FoundationModel::Session.instructions
    assert_equal [["7ハーサル後", 4_000], ["昼食", 4_000]], FoundationModel::Session.prompts
  end

  def test_a_failed_correction_answers_nil_and_writes_the_error_to_stderr
    FoundationModel::Session.error = FoundationModel::TimeoutError.new("no reply")
    saved = $stderr
    capture = Capture.new
    $stderr = capture
    begin
      assert_nil StackChan::Controller::Mind.new.correct("7ハーサル")
    ensure
      $stderr = saved
    end
    assert_equal "[mind] correct error: FoundationModel::TimeoutError: no reply\n", capture.out
  end

  def test_an_unavailable_session_answers_nil_and_is_not_kept
    FoundationModel::Session.unavailable = FoundationModel::UnavailableError.new("Apple Intelligence is off")
    mind = StackChan::Controller::Mind.new
    reply, err = respond_capturing(mind, "やあ")
    assert_nil reply
    assert_equal "[mind] respond error: FoundationModel::UnavailableError: Apple Intelligence is off\n", err
    assert_equal [], FoundationModel::Session.instructions
    FoundationModel::Session.unavailable = nil
    assert_equal "やあ", mind.respond("やあ")
    assert_equal [StackChan::Controller::Mind::PERSONA], FoundationModel::Session.instructions
  end

  def test_a_reply_gets_a_minute_and_a_correction_five_seconds
    mind = StackChan::Controller::Mind.new
    mind.respond("やあ")
    mind.correct("7ハーサル")
    assert_equal [60_000, 5_000], FoundationModel::Session.prompts.map(&:last)
  end

  def test_one_face_is_seen_in_a_picture_kept_in_the_temporary_directory
    Vision.reset
    Vision.finds(faces: [{ x: 0.1 }])
    FakeClock.reset(4_321)
    saved = ENV["TMPDIR"]
    ENV["TMPDIR"] = "#{saved || '/tmp'}/."
    begin
      assert_equal "人の顔が1つ見える", StackChan::Controller::Mind.new.see("j")
      assert_equal "#{ENV['TMPDIR']}/stackchan-sight-4321.jpg", Vision.seen[0][0]
    ensure
      ENV["TMPDIR"] = saved if saved
    end
  end

  def test_a_picture_that_was_not_seen_says_why_on_stderr
    Vision.reset
    Vision.finds(error: Vision::Error.new("no"))
    saved = $stderr
    capture = Capture.new
    $stderr = capture
    begin
      StackChan::Controller::Mind.new.see("j")
    ensure
      $stderr = saved
    end
    assert_equal "[mind] see error: Vision::Error: no\n", capture.out
  end
end
