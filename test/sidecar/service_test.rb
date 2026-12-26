class SidecarServiceTest < Picotest::Test
  def service(session: FakeSession.new)
    mind = StackChan::Controller::Mind.new(timeout_ms: 60_000, session: session)
    StackchanSidecar::Service.new(mind: mind)
  end

  def test_a_bare_prompt_goes_to_the_session_as_is_with_the_timeout
    session = FakeSession.new(reply: "こんにちは！")
    assert_equal "こんにちは！", service(session: session).respond("こんにちは")
    assert_equal [["こんにちは", 60_000]], session.calls
  end

  def test_the_context_becomes_a_situation_above_the_question
    session = FakeSession.new
    service(session: session).respond("元気？", { last_face: "joy", last_say: "やあ", last_heard: "おはよう", last_action: "say" })
    want = "今の状況:\n- 今の表情: joy\n- 自分が直前に言ったこと: 「やあ」\n" \
           "- 直前に相手から聞いた話: 「おはよう」\n\n問いかけ: 元気？"
    assert_equal want, session.calls[0][0]
  end

  def test_transcribe_decodes_every_block_into_one_wav_file_and_deletes_it
    seen = []
    ears = StackchanSidecar::Ears.new("/tmp", 9, run: lambda { |path|
      seen << [path, File.open(path, "rb") { |f| f.read }]
      "  今日は 晴れです\n"
    })
    block = [100, 0, 0, 1].pack("C4") + "\x00" * 128
    service = StackchanSidecar::Service.new(mind: nil, ears: ears)
    assert_equal "今日は 晴れです", service.transcribe(block * 3)
    path, wav = seen[0]
    pcm = wav.byteslice(44, wav.bytesize)
    assert_equal 3 * 512, pcm.bytesize
    assert_equal StackChan::Controller::Adpcm.decode(block), pcm.byteslice(512, 512)
    assert_false File.exist?(path)
  end

  def test_see_is_answered_by_the_mind
    mind = Class.new { def see(jpeg) = "saw #{jpeg.bytesize}" }.new
    assert_equal "saw 3", StackchanSidecar::Service.new(mind: mind).see("abc")
  end

  def test_a_context_without_known_keys_leaves_the_prompt_bare
    session = FakeSession.new
    service(session: session).respond("元気？", { last_action: "chat" })
    assert_equal "元気？", session.calls[0][0]
  end

  def test_a_timeout_a_failed_generation_or_an_unavailable_model_answers_nil
    [FoundationModel::TimeoutError.new("no reply within 60000 ms"),
     FoundationModel::GenerationError.new("guardrail"),
     FoundationModel::UnavailableError.new("Apple Intelligence is off")].each do |error|
      assert_nil service(session: FakeSession.new(error: error)).respond("こんにちは")
    end
  end

  def test_music_reads_a_wav_file_part_by_part
    path = "/tmp/stackchan-sidecar-music-test.wav"
    pcm = [1000, -2000, 3000, -4000, 5000].pack("s<*")
    File.open(path, "wb") do |f|
      f.write("RIFF" + [0].pack("V") + "WAVE" + "fmt " + [16, 1, 1, 8000, 16000, 2, 16].pack("VvvVVvv") +
              "FLLR" + [6].pack("V") + "\0" * 6 + "data" + [pcm.bytesize].pack("V") + pcm)
    end
    parts = [0, 2, 4, 6].map { |at| service.music(path, at, 2) }
    want = StackchanSidecar::Ulaw.encode_pcm(pcm, StackchanSidecar::DEFAULT_GAIN)
    assert_equal [want.byteslice(0, 2), want.byteslice(2, 2), want.byteslice(4, 1), ""], parts
  end

  def test_the_stub_replies_with_the_prompt_cut_to_19_characters
    stub = StackchanSidecar::StubService.new
    assert_equal "stub返答:こんにちは", stub.respond("こんにちは", {})
    assert_equal 19, stub.respond("あいうえおかきくけこさしすせそたちつてと").length
  end

end
