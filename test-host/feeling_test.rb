require 'test/unit'
require 'open3'
require 'tmpdir'
require_relative '../mrbgems/picoruby-stackchan-feeling/lib/bytes_header'

class FeelingTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  MODEL = File.join(ROOT, 'mrbgems/picoruby-stackchan-feeling/model/faces.pik')
  SENTENCES = File.readlines(File.join(ROOT, 'test-host/fixtures/feeling_sentences.tsv'), chomp: true, encoding: 'UTF-8').map { |l| l.split("\t") }

  def chosen(lines, model: MODEL)
    Dir.mktmpdir do |dir|
      BytesHeader.write(model, 'stackchan_feeling_model', File.join(dir, 'stackchan_feeling_model.h'))
      bin = File.join(dir, 'feeling')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-O1', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all',
                                    "-I#{dir}", '-o', bin, File.join(ROOT, 'test-host/fixtures/feeling_lines.c'), '-lm')
      raise out unless status.success?
      out, said, status = Open3.capture3(bin, stdin_data: lines.map { |line| "#{line}\n".b }.join, binmode: true)
      assert status.success?, said
      return out.lines(chomp: true)
    end
  end

  def test_the_sentences_kept_out_of_the_training_get_their_face_or_none
    faces = chosen(SENTENCES.map(&:last))
    answered = SENTENCES.zip(faces).reject { |_, face| face == '-' }
    assert_equal [150, 97, 93], [faces.size, answered.size, answered.count { |(want, _), face| want == face }]
  end

  def test_the_way_a_letter_is_written_does_not_change_the_face
    assert_equal %w[joy joy joy], chosen(['ヤッター、ゴールダ！', 'やったー、ごーるだ！', 'やったー、　ごーるだ！'])
  end

  def test_broken_and_long_text_is_read_to_its_end
    assert_equal 4, chosen(["\xE3".b, "\xF0\x9F".b, "\xFF\xFE\x80".b, 'やった！' * 300]).size
  end

  def test_a_model_cut_short_chooses_nothing
    Dir.mktmpdir do |dir|
      cut = File.join(dir, 'cut.pik')
      File.binwrite(cut, File.binread(MODEL)[0...-1])
      assert_equal %w[-], chosen(['やった！'], model: cut)
    end
  end
end
