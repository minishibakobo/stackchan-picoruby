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

  NAMES = (1..17).map { |i| 'n' * (i % 5 + 1) + i.to_s }
  EDGES = [0x21, 0x2F, 0x30, 0x35, 0x39, 0x3A, 0x40, 0x41, 0x4D, 0x5A, 0x5B, 0x60, 0x61, 0x7E, 0x7F, 0x80, 0xBF, 0xC0, 0x7FF, 0x800, 0x2FFF, 0x3001, 0x3041,
           0x30A0, 0x30A1, 0x30AB, 0x30F6, 0x30F7, 0xFF00, 0xFF01, 0xFF10, 0xFF21, 0xFF5E, 0xFF5F, 0xFFFF, 0x10000, 0x1F600, 0x3FFFF, 0x40000, 0x10FFFF].freeze

  Model = Struct.new(:labels, :bits, :width, :hidden, :temperature, :accept, :scales, :first_bias, :second_bias, :first, :second, :table) do
    def file
      names = NAMES.first(labels).join("\0") + "\0"
      ['PIK1', labels, bits, width, hidden, names.bytesize].pack('a4C4L<') + [temperature, accept, *scales].pack('e*') + names +
        (first_bias + second_bias).pack('e*') + (first + second + table).pack('c*')
    end

    def letters(bytes)
      found = []
      at = 0
      while at < bytes.size && found.size < 80
        c = bytes[at]
        more = [0xC0, 0xE0, 0xF0].count { |from| c >= from }
        c &= 0x3F >> more if more > 0
        bytes[at + 1, more].each { |byte| c = c << 6 | byte & 0x3F }
        at += 1 + more
        c -= 0xFEE0 if c.between?(0xFF01, 0xFF5E)
        next if c <= 0x20 || c == 0x3000
        c += 32 if c.between?(0x41, 0x5A)
        c = 0x30 if c.between?(0x30, 0x39)
        c -= 0x60 if c.between?(0x30A1, 0x30F6)
        found << c
      end
      found
    end

    def row(run)
      hash = run.inject(2_166_136_261 ^ run.size) { |h, letter| (h ^ letter) * 16_777_619 & 0xFFFFFFFF }
      table[((hash ^ hash >> 15) % (1 << bits)) * width, width]
    end

    def shares(text)
      said = letters(text.bytes)
      return if said.empty?
      framed = [1, *said, 2]
      rows = (said.each_cons(1).to_a + framed.each_cons(2).to_a + framed.each_cons(3).to_a).map { |run| row(run) }
      sum = rows.transpose.map(&:sum)
      middle = first_bias.each_index.map { |j| first_bias[j] + sum.each_index.sum { |i| sum[i] * first[i * hidden + j] } * scales[0] * scales[1] / Math.sqrt(rows.size) }
      scores = second_bias.each_index.map { |j| second_bias[j] + middle.each_index.sum { |i| middle[i] > 0 ? middle[i] * second[i * labels + j] : 0 } * scales[2] }
      powers = scores.map { |score| Math.exp((score - scores.max) / temperature) }
      powers.map { |power| power / powers.sum }
    end

    def choice(text)
      of = shares(text) or return '-'
      of.max < accept ? '-' : NAMES[of.index(of.max)]
    end
  end

  def model(labels: 16, bits: 6, width: 64, hidden: 64, accept: 0.0, temperature: 1.5, seed: 6)
    random = Random.new(seed)
    weights = ->(n) { Array.new(n) { random.rand(-127..127) } }
    bias = ->(n) { Array.new(n) { random.rand(-16..16) / 8.0 } }
    Model.new(labels, bits, width, hidden, temperature, accept, [1 / 32.0, 1 / 64.0, 1 / 512.0], bias.(hidden), bias.(labels),
              weights.(width * hidden), weights.(hidden * labels), weights.((1 << bits) * width))
  end

  def chosen_by(model, lines)
    Dir.mktmpdir do |dir|
      file = File.join(dir, 'made.pik')
      File.binwrite(file, model.respond_to?(:file) ? model.file : model)
      return chosen(lines, model: file)
    end
  end

  def sayings
    random = Random.new(7)
    letters = EDGES.map { |c| [c].pack('U') }
    alone = letters.flat_map { |letter| [letter, "a#{letter}b"] }
    long = [1, 2, 79, 80, 81, 82, 200].map { |n| Array.new(n) { letters.sample(random: random) }.join }
    (alone + long + ['', ' ', "\u3000", "\t", 'a b', "a\u3000b"]).map(&:b) + ["\xE3".b, "a\xF0\x9F".b, "\xC0\xA1".b, "\xC3".b, "\xFF\xFE\x80".b]
  end

  def test_a_made_model_chooses_what_its_numbers_say
    [model, model(labels: 3, bits: 4, width: 5, hidden: 7, seed: 42), model(labels: 1, bits: 0, width: 1, hidden: 1, seed: 3)].each do |made|
      assert_equal sayings.map { |text| made.choice(text) }, chosen_by(made, sayings)
    end
  end

  def test_the_first_of_two_equal_faces_is_chosen
    even = model(labels: 2, bits: 0, width: 1, hidden: 1)
    even.first_bias = [0]
    even.second_bias = [0, 0]
    even.first = [127]
    even.second = [0, 127]
    even.table = [0]
    assert_equal NAMES.first(1), chosen_by(even, %w[a])
  end

  def test_a_face_is_chosen_only_when_it_is_sure_enough
    shares = sayings.filter_map { |text| model.shares(text)&.max }.sort
    made = model(accept: (shares[shares.size / 2] + shares[shares.size / 2 + 1]) / 2)
    wanted = sayings.map { |text| made.choice(text) }
    assert_operator wanted.count('-'), :>, 20
    assert_operator wanted.uniq.size, :>, 8
    assert_equal wanted, chosen_by(made, sayings)
  end

  def test_a_model_that_is_too_big_or_no_model_chooses_nothing
    [model(labels: 16).file.sub('PIK1', 'PIK2'), model(labels: 16).file + "\0", model(labels: 17), model(width: 65), model(hidden: 65)].each do |made|
      assert_equal %w[- -], chosen_by(made, %w[a b])
    end
  end

  def test_the_bytes_of_the_header_are_the_bytes_of_the_file
    Dir.mktmpdir do |dir|
      to = File.join(dir, 'made/of.h')
      File.binwrite(File.join(dir, 'of'), (0..49).to_a.pack('C*'))
      BytesHeader.write(File.join(dir, 'of'), 'of', to)
      assert_equal "static const unsigned char of[] = {\n#{[0..23, 24..47, 48..49].map { |row| row.to_a.join(',') }.join(",\n")}\n};\n", File.read(to)
    end
  end
end
