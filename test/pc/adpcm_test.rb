class AdpcmTest < Picotest::Test
  IMA_STEPS = [
    7, 8, 9, 10, 11, 12, 13, 14, 16, 17, 19, 21, 23, 25, 28, 31, 34, 37, 41, 45, 50, 55, 60, 66, 73, 80, 88, 97, 107,
    118, 130, 143, 157, 173, 190, 209, 230, 253, 279, 307, 337, 371, 408, 449, 494, 544, 598, 658, 724, 796, 876, 963,
    1060, 1166, 1282, 1411, 1552, 1707, 1878, 2066, 2272, 2499, 2749, 3024, 3327, 3660, 4026, 4428, 4871, 5358, 5894,
    6484, 7132, 7845, 8630, 9493, 10442, 11487, 12635, 13899, 15289, 16818, 18500, 20350, 22385, 24623, 27086, 29794,
    32767
  ]
  IMA_MOVES = [-1, -1, -1, -1, 2, 4, 6, 8]

  def decoded(first, index, codes)
    bytes = codes.each_slice(2).map { |low, high| low | ((high || 0) << 4) }
    StackChan::Controller::Adpcm.decode([first & 0xFF, (first >> 8) & 0xFF, index, 0, *bytes].pack("C*")).unpack("s<*")
  end

  def parts(code, step)
    (code & 4 == 0 ? 0 : step) + (code & 2 == 0 ? 0 : step >> 1) + (code & 1 == 0 ? 0 : step >> 2)
  end

  def after(heard, code, step)
    change = parts(code, step) + (step >> 3)
    [[heard + (code & 8 == 0 ? change : -change), 32767].min, -32768].max
  end

  def next_index(index, code) = [[index + IMA_MOVES[code & 7], 0].max, 88].min

  def encoded_by_hand(samples)
    heard = 0
    index = 0
    samples.map do |sample|
      step = IMA_STEPS[index]
      size = (0..7).select { |code| parts(code, step) <= (sample - heard).abs }.last
      code = sample < heard ? size | 8 : size
      heard = after(heard, code, step)
      index = next_index(index, code)
      code
    end
  end

  def encoded(samples)
    bytes = StackChan::Controller::Adpcm.new.encode(samples.pack("s<*")).bytes
    bytes.map { |byte| [byte & 15, byte >> 4] }.flatten(1)
  end

  def test_each_of_the_89_steps_moves_the_sound_by_its_size
    (0..88).each do |index|
      assert_equal [after(-30000, 4, IMA_STEPS[index])], decoded(-30000, index, [4])[0, 1]
    end
  end

  def test_every_code_moves_the_sound_and_the_next_step
    [0, 3, 40, 84, 88].each do |index|
      (0..15).each do |code|
        once = after(100, code, IMA_STEPS[index])
        assert_equal [once, after(once, 4, IMA_STEPS[next_index(index, code)])], decoded(100, index, [code, 4])
      end
    end
  end

  def test_the_first_value_has_a_sign_and_two_bytes
    assert_equal [0x1234, 0x1234], decoded(0x1234, 0, [0, 0])
    assert_equal [-2, -2], decoded(-2, 0, [0, 0])
    assert_equal [32767, 32767], decoded(32767, 0, [0, 0])
    assert_equal [-32768, -32768], decoded(-32768, 0, [0, 0])
  end

  def test_the_sound_stops_at_the_loudest_value
    assert_equal [32767, 32767], decoded(32000, 88, [7, 7])
    assert_equal [-32768, -32768], decoded(-32000, 88, [15, 15])
  end

  def test_a_block_without_sound_is_empty
    assert_equal "", StackChan::Controller::Adpcm.decode("\0\0\0\1")
  end

  def test_the_encoder_takes_the_largest_code_that_does_not_go_past_the_sample
    noise = [1]
    399.times { noise << (noise.last * 75 + 74) % 65537 }
    noise = noise.map { |n| (n % 65536) - 32768 }
    square = (0...80).map { |i| i % 20 < 10 ? 32767 : -32768 }
    steps = (-40..40).map { |n| n * 3 } + [0]
    slope = (0...120).map { |i| i * i - 7000 }
    [noise, square, steps.first(80), slope].each do |samples|
      assert_equal encoded_by_hand(samples), encoded(samples)
    end
  end

  def test_a_sound_that_ends_in_the_middle_of_a_pair_is_filled_with_silence
    encoder = StackChan::Controller::Adpcm.new
    assert_equal [0x07], encoder.encode([5000].pack("s<")).bytes.map { |byte| byte & 15 }
    assert_equal encoded_by_hand([5000, 0]), encoded([5000])
    assert_equal encoded_by_hand([5000, -300, 0, 0]), encoded([5000, -300]) + encoded_by_hand([5000, -300, 0, 0])[2, 2]
    assert_equal [1, 1, 2, 2], [1, 4, 5, 8].map { |bytes| StackChan::Controller::Adpcm.new.encode("\0" * bytes).bytesize }
  end

  def test_one_sound_can_be_encoded_part_by_part
    samples = (0...64).map { |i| (i * 977) % 20_000 - 10_000 }
    encoder = StackChan::Controller::Adpcm.new
    parts = samples.each_slice(16).map { |part| encoder.encode(part.pack("s<*")) }
    assert_equal StackChan::Controller::Adpcm.new.encode(samples.pack("s<*")), parts.join
  end

  def test_every_byte_of_a_block_is_two_samples
    codes = [1, 2, 3, 4, 5, 9, 10, 0]
    heard = 50
    index = 3
    wanted = codes.map do |code|
      heard = after(heard, code, IMA_STEPS[index])
      index = next_index(index, code)
      heard
    end
    assert_equal wanted, decoded(50, 3, codes)
  end

  def test_one_over_the_loudest_value_is_the_loudest_value
    assert_equal [32767], decoded(32767, 0, [1])[0, 1]
  end

  def test_what_is_missing_of_a_pair_is_zero
    assert_equal [0, 0], encoded([0])
  end

  def test_the_encoder_follows_a_sound_that_passes_the_loudest_value_by_one
    samples = [7053] * 20 + [32767] * 20
    assert_equal encoded_by_hand(samples), encoded(samples)
  end
end
