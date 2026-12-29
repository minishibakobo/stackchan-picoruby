class MacMindTest < Picotest::Test
  @@made = nil
  DIR = ENV['TMPDIR']

  def mind(command)
    @@made = (@@made || 0) + 1
    path = "#{DIR}/stackchan-transcriber-#{@@made}.sh"
    File.open(path, "w") { |f| f.write("#!/bin/sh\n#{command}\n") }
    IO.popen("chmod +x '#{path}'").close
    MacMind.new(dir: DIR, transcriber: path, seer: [path, "photo of"])
  end

  def block
    [100, 0, 0, 1].pack("C4") + "\x00" * 128
  end

  def left_over
    IO.popen("ls #{DIR}/heard-1.* #{DIR}/seen-1.* 2>/dev/null") { |io| io.read }.to_s
  end

  def turns_during
    turns = 0
    going = true
    task = Task.new(name: "beside") do
      while going
        turns += 1
        sleep_ms 10
      end
    end
    yield
    going = false
    task.join
    turns
  end

  def test_transcribe_hands_every_block_over_as_one_wav_file_and_deletes_it
    kept = "#{DIR}/stackchan-heard-copy.wav"
    assert_equal "今日は 晴れです", mind("cp \"$1\" #{kept} && echo '  今日は 晴れです'").transcribe(block * 3)
    pcm = File.open(kept, "rb") { |f| f.read }.to_s.byteslice(44, 4096).to_s
    assert_equal 3 * 512, pcm.bytesize
    assert_equal StackChan::Controller::Adpcm.decode(block), pcm.byteslice(512, 512)
    assert_equal "", left_over
  end

  def test_see_hands_the_photo_to_a_process_of_its_own_and_deletes_it
    kept = "#{DIR}/stackchan-seen-copy.jpg"
    assert_equal "photo of 人の顔が1つ見える", mind("cp \"$2\" #{kept} && echo \"$1 人の顔が1つ見える\"").see("jpeg bytes")
    assert_equal "jpeg bytes", File.open(kept, "rb") { |f| f.read }
    assert_equal "", left_over
  end

  def test_see_is_nil_when_nothing_is_seen_or_the_process_fails
    assert_nil mind("echo").see("j")
    assert_nil mind("exit 1").see("j")
    assert_nil MacMind.new(dir: DIR, transcriber: "", seer: ["/nowhere/see"]).see("j")
    assert_equal "", left_over
  end

  def test_the_process_that_sees_says_what_vision_found_in_the_photo
    root = ENV["STACKCHAN_REPO_ROOT"].to_s
    eyes = "#{DIR}/stackchan-eyes.rb"
    File.open(eyes, "w") do |f|
      f.write("module Vision\n  class Error < StandardError; end\n  def self.detect_faces(path) = File.exist?(path) ? [1, 2] : []\n" \
              "  def self.recognize_text(_path) = \"Ruby\\nKaigi\"\nend\nload \"#{root}/pc/stackchan-pico/app/boot_see.rb\"\n")
    end
    seen = MacMind.new(dir: DIR, transcriber: "", seer: [ENV["RUBY"].to_s, eyes, root]).see("jpeg bytes")
    assert_equal "人の顔が2つ見える。「Ruby Kaigi」という文字が見える", seen
    File.delete(eyes)
  end

  def test_other_tasks_run_while_a_photo_is_looked_at
    assert_true turns_during { assert_equal "Ruby", mind("sleep 1; echo Ruby").see("j") } >= 30
  end

  def test_other_tasks_run_while_the_words_are_awaited
    assert_true turns_during { assert_equal "はい", mind("sleep 1; echo はい").transcribe(block) } >= 30
  end

  def test_a_transcriber_that_fails_or_is_missing_hears_nothing
    assert_equal "", mind("exit 1").transcribe(block)
    assert_equal "", MacMind.new(dir: DIR, transcriber: "/nowhere/transcribe", seer: ["/nowhere/see"]).transcribe(block)
    assert_equal "", left_over
  end

  def test_music_reads_a_wav_file_part_by_part
    path = "#{DIR}/stackchan-music-test.wav"
    pcm = [1000, -2000, 3000, -4000, 5000].pack("s<*")
    File.open(path, "wb") do |f|
      f.write("RIFF" + [0].pack("V") + "WAVE" + "fmt " + [16, 1, 1, 8000, 16000, 2, 16].pack("VvvVVvv") +
              "FLLR" + [6].pack("V") + "\0" * 6 + "data" + [pcm.bytesize].pack("V") + pcm)
    end
    real = MacMind.new(dir: DIR, transcriber: "", seer: [])
    parts = [0, 4, 8, 12].map { |at| real.music(path, at, 4) }
    assert_equal [[50, -100], [150, -200], [250], []], parts.map { |part| part.unpack("s<*") }
    assert_equal parts[0], StubMind.new(dir: DIR, transcriber: "", seer: []).music(path, 0, 4)
  end

  def test_the_stub_answers_without_a_model
    stub = StubMind.new(dir: DIR, transcriber: "", seer: [])
    assert_equal "stub返答:こんにちは", stub.respond("こんにちは", {})
    assert_equal 19, stub.respond("あいうえおかきくけこさしすせそたちつてと").length
    assert_equal "3 bytesの写真", stub.see("abc")
    assert_equal "stub聞き取り:2", stub.transcribe(block * 2)
  end
end
