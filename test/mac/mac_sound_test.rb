class MacSoundTest < Picotest::Test
  @@made = nil
  DIR = ENV['TMPDIR']

  def sound(command)
    @@made = (@@made || 0) + 1
    path = "#{DIR}/stackchan-transcriber-#{@@made}.sh"
    File.open(path, "w") { |f| f.write("#!/bin/sh\n#{command}\n") }
    IO.popen("chmod +x '#{path}'").close
    MacSound.new(dir: DIR, transcriber: path)
  end

  def block
    [100, 0, 0, 1].pack("C4") + "\x00" * 128
  end

  def left_over
    IO.popen("ls #{DIR}/heard-1.* 2>/dev/null") { |io| io.read }.to_s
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
    assert_equal "今日は 晴れです", sound("cp \"$1\" #{kept} && echo '  今日は 晴れです'").transcribe(block * 3)
    pcm = File.open(kept, "rb") { |f| f.read }.to_s.byteslice(44, 4096).to_s
    assert_equal 3 * 512, pcm.bytesize
    assert_equal StackChan::Controller::Adpcm.decode(block), pcm.byteslice(512, 512)
    assert_equal "", left_over
  end

  def test_other_tasks_run_while_the_words_are_awaited
    assert_true turns_during { assert_equal "はい", sound("sleep 1; echo はい").transcribe(block) } >= 30
  end

  def test_a_transcriber_that_fails_or_is_missing_hears_nothing
    assert_equal "", sound("exit 1").transcribe(block)
    assert_equal "", MacSound.new(dir: DIR, transcriber: "/nowhere/transcribe").transcribe(block)
    assert_equal "", left_over
  end

  def test_a_sound_nobody_reads_is_given_up_and_deleted
    dictation = StackChan::Controller::Dictation.new(dir: DIR, limit_ms: 100)
    assert_equal "", dictation.words(block)
    assert_equal "", left_over
  end

  def test_the_sound_appears_under_its_name_only_when_it_is_whole
    seen = nil
    dictation = StackChan::Controller::Dictation.new(dir: DIR) do |wav, words|
      seen = [File.exist?("#{wav}.part"), File.open(wav, "rb") { |f| f.read }.bytesize]
      File.open(words, "w") { |f| f.write("はい\n") }
    end
    assert_equal "はい", dictation.words(block)
    assert_equal [false, 44 + 512], seen
  end

  def test_music_reads_a_wav_file_part_by_part
    path = "#{DIR}/stackchan-music-test.wav"
    pcm = [1000, -2000, 3000, -4000, 5000].pack("s<*")
    File.open(path, "wb") do |f|
      f.write("RIFF" + [0].pack("V") + "WAVE" + "fmt " + [16, 1, 1, 8000, 16000, 2, 16].pack("VvvVVvv") +
              "FLLR" + [6].pack("V") + "\0" * 6 + "data" + [pcm.bytesize].pack("V") + pcm)
    end
    real = MacSound.new(dir: DIR, transcriber: "")
    parts = [0, 4, 8, 12].map { |at| real.music(path, at, 4) }
    assert_equal [[50, -100], [150, -200], [250], []], parts.map { |part| part.unpack("s<*") }
  end
end
