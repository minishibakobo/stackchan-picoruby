require 'test/unit'
require 'open3'
require 'tmpdir'

class ReadingTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  TOO_LONG = 3

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'reading')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all',
                                    '-o', @bin, File.join(ROOT, 'test-host/fixtures/reading.c'))
      raise out unless status.success?
    end

    def shutdown = FileUtils.remove_entry(@dir)
  end

  def reading(text, *alone)
    out, status = Open3.capture2(self.class.bin, *alone, stdin_data: text)
    return status.exitstatus unless status.success?
    out.force_encoding('UTF-8')
  end

  def test_kana_marks_letters_and_digits_become_what_the_voice_reads
    assert_equal 'キョーワ_イイテンキデス', reading('きょーわ、いいてんきです。')
    assert_equal 'ホントー?', reading('ホントー？')
    assert_equal 'ルビーティーティーエス', reading('るびーTTS')
    assert_equal 'ヨンゴー', reading('45')
  end

  def test_a_long_mark_with_nothing_to_lengthen_is_left_out
    assert_equal 'アー_ア', reading('ーあー、ーあ')
    assert_equal 'アッカ', reading('あっーか')
  end

  def test_a_small_letter_stands_alone_only_when_asked
    assert_equal 'カャ', reading('かゃ')
    assert_equal 'カヤ', reading('かゃ', 'alone')
  end

  def test_what_has_no_sound_leaves_nothing
    assert_equal '', reading('。、')
    assert_equal 'アイ', reading('あ😀龘い')
  end

  def test_the_accent_marks_of_the_voice_do_not_come_from_a_text
    assert_equal 'アイ', reading(%(あ'/い))
  end

  def test_what_does_not_fit_is_refused
    assert_equal TOO_LONG, reading('W' * 120)
    assert_equal 'キャ' * 20, reading('きゃ' * 20)
  end
end
