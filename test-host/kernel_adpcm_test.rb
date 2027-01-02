require 'test/unit'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/adpcm'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm'

class KernelAdpcmTest < Test::Unit::TestCase
  Other = StackChan::Controller::Adpcm

  def setup
    @coder = StackchanAdpcm.new
  end

  def heard(predicted, index, codes)
    Other.decode([predicted, index, 0, *codes.each_slice(2).map { |low, high| low | high << 4 }].pack('s<C*')).unpack('s<*')
  end

  def at(predicted, index)
    StackchanAdpcm.new.tap do |coder|
      coder.instance_variable_set(:@predicted, predicted)
      coder.instance_variable_set(:@index, index)
    end
  end

  def codes_of(samples) = Other.new.encode(samples.pack('s<*')).bytes.flat_map { |byte| [byte & 15, byte >> 4] }

  def test_it_decodes_as_the_controller_does_from_every_step
    (0..88).each do |index|
      (0..15).each do |code|
        [0, 32_767, -32_768].each do |predicted|
          coder = at(predicted, index)
          assert_equal heard(predicted, index, [code, 4]), [coder.decode(code), coder.decode(4)]
        end
      end
    end
  end

  def test_it_encodes_as_the_controller_does
    random = Random.new(2)
    noise = Array.new(4000) { random.rand(-32_768..32_767) }
    soft = Array.new(4000) { |i| (300 * Math.sin(i / 5.0)).round + random.rand(-4..4) }
    peak = [7053] * 20 + [32_767] * 20
    [noise, soft, peak].each do |samples|
      coder = StackchanAdpcm.new
      assert_equal codes_of(samples), samples.map { |sample| coder.encode(sample) }
      assert_equal heard(0, 0, codes_of(samples)).last, coder.predicted
    end
  end

  def test_it_starts_again_from_nothing
    assert_equal [0, 0], [@coder.predicted, @coder.index]
    @coder.encode(5000)
    assert_equal [11, 8], [@coder.predicted, @coder.index]
    @coder.reset
    assert_equal [0, 0], [@coder.predicted, @coder.index]
  end
end
