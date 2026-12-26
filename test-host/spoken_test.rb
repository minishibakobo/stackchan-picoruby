require 'test/unit'
require 'open3'
require 'tmpdir'

class SpokenTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  def spoken(text)
    Dir.mktmpdir do |dir|
      bin = File.join(dir, 'spoken')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-o', bin, File.join(ROOT, 'test-host/fixtures/spoken.c'))
      raise out unless status.success?
      out, status = Open3.capture2(bin, stdin_data: text)
      assert status.success?
      return out.force_encoding('UTF-8')
    end
  end

  def test_what_the_engine_can_read_stays
    text = "きょうは、いいてんきー。Rubyは10ばい「たのしい」！ほんと？ 25℃・50%…"
    assert_equal text, spoken(text)
  end

  def test_what_has_no_sound_is_left_out_and_the_rest_is_spoken
    assert_equal "やったね。またね", spoken("やったね😀。龘また♪ね👨‍👩‍👧")
    assert_equal "", spoken("😀🎉")
  end

  def test_the_marks_of_the_engine_do_not_come_from_a_text
    assert_equal "a:1b", spoken("{a:1}|b^")
  end
end
