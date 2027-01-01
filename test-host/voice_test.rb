require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'

class VoiceTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'voice')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all',
                                    "-I#{ROOT}/test-host/fixtures/voice", '-o', @bin, File.join(ROOT, 'test-host/fixtures/voice_player.c'))
      raise out unless status.success?
    end

    def shutdown = FileUtils.remove_entry(@dir)
  end

  def run_with(*words)
    out, status = Open3.capture2e({ 'ASAN_OPTIONS' => 'detect_leaks=0' }, self.class.bin, *words)
    assert status.success?, out
    out.force_encoding('UTF-8').lines(chomp: true)
  end

  def said(lines) = lines.grep(/\Asay /).map { |line| line.delete_prefix('say ') }

  def test_a_text_becomes_a_reading_and_16_khz_sound_and_ends_done
    lines = run_with('きょうは、いい？')
    assert_equal ['キョウハ_イイ?'], said(lines)
    assert_equal 'started 1 allocations 1 loudest 1000 rate 16000 finished 1', lines[-2]
    assert_match(/\Adone,error:,kana_ms:0,first_ms:0,speech_ms:18,spent_ms:0,late:0,stack_free:1,internal_free:2,internal_least:3\z/, lines[-1])
  end

  def test_the_memory_is_taken_once
    assert_match(/allocations 1 /, run_with('あ', 'い')[-2])
  end

  def test_the_loudness_is_a_permille_and_never_wraps
    assert_match(/loudest 145 /, run_with('permille=145', 'あ')[-2])
    assert_match(/loudest 32767 /, run_with('sample=30000', 'permille=2000', 'あ')[-2])
    assert_match(/loudest -32768 /, run_with('sample=-30000', 'permille=2000', 'あ')[-2])
  end

  def test_a_long_text_is_spoken_piece_by_piece_with_nothing_lost
    text = 'あいうえおかきくけこさしすせそたちつてと' * 6
    pieces = said(run_with(text))
    assert_operator pieces.size, :>, 1
    assert_equal text.tr('ぁ-ん', 'ァ-ン'), pieces.join
  end

  def test_a_piece_the_voice_finds_too_long_is_made_shorter
    pieces = said(run_with('most=20', 'あ' * 40))
    assert_equal ['ア' * 20, 'ア' * 20], pieces
  end

  def test_what_the_voice_cannot_read_is_tried_with_its_small_letters_alone_and_what_has_no_sound_is_passed_over
    assert_equal ['カヤ'], said(run_with('かゃ'))
    lines = run_with('😀🎉')
    assert_empty said(lines)
    assert_match(/\Adone,error:,/, lines[-1])
  end

  def test_a_piece_that_cannot_be_said_is_told_and_does_not_fail_the_rest
    lines = run_with('most=0', 'あい')
    assert_match(/\Adone,error:reading -3,/, lines[-1])
  end

  def test_someone_who_speaks_over_it_ends_it_as_cut_and_it_speaks_again
    lines = run_with('cut=1', 'あ', 'cut=-1', 'い')
    assert_match(/\Acut,error:,/, lines.grep(/\Acut/).first)
    assert_match(/\Adone,/, lines[-1])
  end

  def test_what_is_missing_fails_with_its_name
    assert_equal ['started 0 allocations 1 loudest 0 rate 0 finished 0', 'failed,error:memory'], run_with('dictionary=-2', 'あ').then { |a, b| [a, b[/\A[^,]+,[^,]+/]] }
    assert_match(/\Afailed,error:kana,/, run_with('kana=-1', 'あ')[-1])
    assert_match(/\Afailed,error:task,/, run_with('runs=0', 'あ')[-1])
  end

  def test_a_second_text_is_refused_while_it_speaks_and_so_is_one_that_does_not_fit
    assert_include run_with('again=1', 'あ'), 'again 0 state 1'
    assert_match(/\Astarted 0 /, run_with('あ' * 342)[0])
  end
end
