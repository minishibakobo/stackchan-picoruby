class AW88298Test < Picotest::Test
  def test_aw88298_init_writes_8khz_as_big_endian_reg_hi_lo_triples
    seq = AW88298.aw88298_init_writes(8000)
    assert_equal [0x61, 0x06, 0x73], seq[0]
    assert_equal [0x04, 0x40, 0x40], seq[1]
    assert_equal [0x05, 0x00, 0x08], seq[2]
    assert_equal [0x06, 0x14, 0xC0], seq[3]
    assert_equal [0x0C, 0x00, 0x64], seq[4]
  end

  def test_aw88298_reg06_16khz
    assert_equal 0x14C3, AW88298.aw88298_reg06(16000)
  end

  def test_aw88298_reg06_tells_the_neighbours_of_the_table_apart
    assert_equal [0x14C1, 0x14C4, 0x14C5], [11025, 22050, 24000].map { |rate| AW88298.aw88298_reg06(rate) }
  end

  def test_aw88298_reg06_gives_every_entry_of_the_table_to_its_rates
    [4, 5, 6, 8, 10, 11, 15, 20, 22, 44].each_with_index do |rate, index|
      assert_equal 0x14C0 | index, AW88298.aw88298_reg06(rate * 2205)
      assert_equal 0x14C0 | index, AW88298.aw88298_reg06(rate * 2205 + 1102)
      assert_equal 0x14C0 | [index + 1, 9].min, AW88298.aw88298_reg06(rate * 2205 + 1103)
    end
  end

  def test_aw88298_reg06_clamps_a_rate_above_the_table_to_the_last_entry
    assert_equal 0x14C9, AW88298.aw88298_reg06(192000)
  end

  def test_init_amp_writes_registers_via_i2c
    i2c = FakeI2C.new
    spk = AW88298.new(i2c: i2c)
    spk.init_amp(8000)
    assert_equal 5, i2c.writes.length
    assert_equal [0x36, [0x61, 0x06, 0x73]], i2c.writes[0]
  end

  def speaker(i2c, **opts)
    AW88298.new(i2c: i2c, **opts)
  end

  def test_init_amp_writes_the_volume_given_in_db
    i2c = FakeI2C.new
    speaker(i2c, volume_db: -3).init_amp(8000)
    assert_equal [0x36, [0x0C, 0x06, 0x64]], i2c.writes[4]
  end

  def test_volume_db_writes_register_0c_in_half_db_steps
    i2c = FakeI2C.new
    spk = speaker(i2c)
    spk.volume_db = -24
    assert_equal [[0x36, [0x0C, 0x30, 0x64]]], i2c.writes
    assert_equal(-24, spk.volume_db)
  end

  def test_volume_db_truncates_toward_louder_like_esp_codec_dev
    i2c = FakeI2C.new
    speaker(i2c).volume_db = -10.3
    assert_equal [0x36, [0x0C, 0x14, 0x64]], i2c.writes.last
  end

  def test_volume_db_starts_at_0
    assert_equal 0, speaker(FakeI2C.new).volume_db
  end

  def test_volume_db_goes_down_to_minus_96
    i2c = FakeI2C.new
    speaker(i2c).volume_db = -96
    assert_equal [0x36, [0x0C, 0xC0, 0x64]], i2c.writes.last
  end

  def test_volume_db_outside_0_to_minus_96_raises
    spk = speaker(FakeI2C.new)
    assert_raise(ArgumentError) { spk.volume_db = 1 }
    assert_raise(ArgumentError) { spk.volume_db = -97 }
    assert_raise(ArgumentError) { speaker(FakeI2C.new, volume_db: 3) }
  end
end
