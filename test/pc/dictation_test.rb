class DictationTest < Picotest::Test
  DIR = ENV["TMPDIR"] || "/tmp"
  BLOCK = [0, 0, 0, 1].pack("C4") + "\0" * 128

  def setup
    FakeClock.reset(0)
  end

  def written(path, text)
    File.open(path, "w") { |f| f.write(text) }
  end

  def test_each_sound_has_its_own_name_and_old_words_are_not_read_again
    written("#{DIR}/heard-1.txt", "まえの言葉")
    asked = []
    dictation = StackChan::Controller::Dictation.new(dir: DIR) do |sound, words|
      asked << [sound, words, File.exist?(words), File.open(sound, "rb") { |f| f.read }.bytesize]
      written(words, " いま #{asked.size}\n")
    end
    assert_equal ["いま 1", "いま 2"], [dictation.words(BLOCK), dictation.words(BLOCK * 2)]
    assert_equal [["#{DIR}/heard-1.wav", "#{DIR}/heard-1.txt", false, 44 + 512],
                  ["#{DIR}/heard-2.wav", "#{DIR}/heard-2.txt", false, 44 + 1024]], asked
    assert_equal [], asked.map { |sound, words| [sound, words] }.flatten(1).select { |path| File.exist?(path) }
  end

  def test_words_that_never_come_are_awaited_for_the_time_given
    assert_equal "", StackChan::Controller::Dictation.new(dir: DIR, limit_ms: 100).words(BLOCK)
    assert_equal [50, 50], FakeClock.sleeps
    assert_false File.exist?("#{DIR}/heard-1.wav")
  end

  def test_words_are_awaited_for_a_minute
    StackChan::Controller::Dictation.new(dir: DIR).words(BLOCK)
    assert_equal 60_000, FakeClock.now
  end
end
