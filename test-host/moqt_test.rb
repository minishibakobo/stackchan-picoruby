require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'

class MoqtTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  VECTORS = File.readlines(File.join(ROOT, 'test-host/fixtures/moqt_vectors.txt'), chomp: true).to_h do |line|
    words, hex = line.split(' => ')
    [words, hex.gsub(/\[(\d+)\]/) { '5a' * Regexp.last_match(1).to_i }]
  end
  FROM_THE_DRAFT = { '25' => 37, '8025' => 37, 'bbbd' => 15_293, 'ed7f3e7d' => 226_442_877, 'faa1a0e403d8' => 2_893_212_287_960,
                     'fc8998abc66bc0' => 151_288_809_941_952, 'fefa318fa8e3ca11' => 70_423_237_261_249_041, 'ff' * 9 => 2**64 - 1 }.freeze

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'moqt')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-Wno-format-security', '-fsanitize=address,undefined', '-fno-sanitize-recover=all',
                                    '-o', @bin, File.join(ROOT, 'test-host/fixtures/moqt_player.c'), File.join(ROOT, 'mrbgems/picoruby-moqt/src/moqt.c'))
      raise out unless status.success?
    end

    def shutdown = FileUtils.rm_rf(@dir)
  end

  def play(lines)
    out, shown, status = Open3.capture3(self.class.bin, stdin_data: lines.join("\n") + "\n")
    assert status.success?, "#{status}\n#{shown}"
    out.lines(chomp: true)
  end

  def read(kind, hex, step = 4096) = play(["read #{kind} #{step} #{hex}"]).first
  def number(value) = play(["vi64 #{value}"]).first
  def message(type, body) = number(type) + number(body.size / 2) + body

  def test_every_message_and_object_is_written_as_moqt_js_writes_it
    assert_equal VECTORS.values, play(VECTORS.keys)
  end

  def test_what_moqt_js_wrote_is_read_back_wherever_it_is_cut
    [1, 2, 7, 480, 20_000].each do |step|
      lines = VECTORS.map { |words, hex| "read #{words[/\w+/]} #{step} #{hex}" }
      assert_equal VECTORS.keys, play(lines), "cut every #{step} bytes"
    end
  end

  def test_the_numbers_of_the_draft_are_read_the_long_forms_too
    assert_equal FROM_THE_DRAFT.values.map { |value| "vi64 #{value}" }, play(FROM_THE_DRAFT.keys.map { |hex| "read vi64 9 #{hex}" })
  end

  def test_what_ends_too_soon_is_told_from_what_is_wrong
    assert_equal %w[short short short], [read('vi64', ''), read('vi64', '80'), read('vi64', 'ff00000000000000')]
    setup = VECTORS['setup picoruby-moqt']
    assert_equal 'short', read('setup', setup[0...-2])
    picture = VECTORS.find { |words, _| words.start_with?('subgroup 2 0') }.last
    assert_equal 'wrong 0x203', read('subgroup', picture[0...-2])[/wrong.*/]
    assert_equal 'wrong 0x203', read('subgroup', picture[0, 4])
  end

  def test_type_flags_the_draft_does_not_allow_are_refused
    %w[10 22 40 8100].each { |flags| assert_equal 'wrong 0x200', read('datagram', "#{flags}0100000000") }
    %w[00 0f 16 1e 36 8110].each { |flags| assert_equal 'wrong 0x200', read('subgroup', "#{flags}0100000000") }
  end

  def test_objects_that_contradict_themselves_are_refused
    assert_equal 'wrong 0x201', read('datagram', '0d010000')
    assert_equal 'wrong 0x202', read('datagram', '2d010002100503')
    assert_equal 'wrong 0x202', read('datagram', '2c010001')
    assert_equal 'wrong 0x201', read('datagram', '2c0100005a')
    assert_equal 'wrong 0x201', read('datagram', '0d01000410050006')
    assert_equal 'wrong 0x201', read('datagram', "0d010005#{number(0x4000)}005a")
    assert_equal 'wrong 0x202', read('subgroup', '31010000021005' + '0003')
    assert_equal 'wrong 0x201', read('subgroup', '300100' + '000003' + '00015a')[/wrong.*/]
    assert_equal 'wrong 0x400', read('subgroup', '300100' + '00015a' + 'ff' * 9 + '015a')[/wrong.*/]
  end

  def test_messages_that_break_the_rules_are_refused_with_the_draft_s_code
    assert_equal 'wrong 0x300', read('setup', message(0x2F00, '0709'))
    assert_equal 'wrong 0x401', read('setup', message(0x2F00, "07#{number(65_536)}"))
    assert_equal 'wrong 0x400', read('setup', message(0x2F00, '0700' + 'ff' * 9 + '00'))
    assert_equal 'wrong 0x305', read('request_ok', message(0x07, '011101'))
    assert_equal 'wrong 0x301', read('request_ok', message(0x07, '000801'))
    assert_equal 'request_ok', read('request_ok', message(0x07, '010805'))
    assert_equal 'wrong 0x300', read('publish_done', message(0x0B, '02000000'))
    assert_equal 'wrong 0x302', read('publish', message(0x1D, '0101000161010000'))
    assert_equal 'wrong 0x302', read('publish', message(0x1D, "01#{number(33)}"))
    assert_equal 'wrong 0x305', read('publish', message(0x1D, '0100016101011000'))
  end

  def test_a_setup_option_it_does_not_know_is_passed_over
    assert_equal 'setup abc', read('setup', message(0x2F00, '0405' + '0303616263' + '02020102'))
  end

  def test_a_property_that_has_to_be_understood_is_pointed_out
    known = VECTORS['publish 1 1 sound 1000 0 1'].delete_prefix('1d20')
    assert_equal 'publish 1 1 sound 1000 0 1 mandatory 16386', read('publish', message(0x1D, known + number(0x4002 - 0x22) + '00'))
  end

  def test_no_bytes_make_a_reader_touch_what_is_not_its_own
    random = Random.new(23)
    lines = 3000.times.map do
      words, hex = VECTORS.to_a[random.rand(21...VECTORS.size)]
      bytes = [hex[0, 200]].pack('H*')
      random.rand(1..3).times { bytes.setbyte(random.rand(bytes.bytesize), random.rand(256)) }
      "read #{words[/\w+/]} #{random.rand(1..40)} #{bytes.unpack1('H*')}"
    end
    said = play(['any', *lines]).drop(1)
    assert_equal 3000, said.size
    assert_operator said.count { |line| line.include?('wrong') }, :>, 300
  end
end
