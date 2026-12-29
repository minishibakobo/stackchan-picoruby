class FT6336Test < Picotest::Test
  def setup
    @i2c   = FakeI2C.new
    @panel = FT6336.new(@i2c)
  end

  def touch(x, y, fingers: 1, flag: 0x80, id: 0x10)
    @i2c.script_reads([fingers, flag | (x >> 8), x & 0xFF, id | (y >> 8), y & 0xFF, 0x00])
  end

  def lift
    @i2c.script_reads([0x00, 0xFF, 0xFF, 0xFF, 0xFF, 0xFF])
  end

  def test_new_touches_no_register
    assert_equal [], @i2c.writes
    assert_equal [], @i2c.reads
  end

  def test_read_asks_for_six_bytes_from_the_status_register
    @panel.read
    assert_equal [[0x38, 6, [0x02]]], @i2c.reads
  end

  def test_read_returns_the_far_corner
    @i2c.script_reads([0x01, 0x01, 0x3F, 0x00, 0xEF, 0x00])
    assert_equal [319, 239], @panel.read
  end

  def test_read_drops_the_event_and_the_finger_number_in_the_upper_bits
    touch(300, 200)
    assert_equal [300, 200], @panel.read
  end

  def test_read_takes_the_upper_bits_of_both_axes
    touch(0x123, 0x145)
    assert_equal [0x123, 0x145], @panel.read
  end

  def test_read_without_a_finger_is_nil
    lift
    assert_nil @panel.read
  end

  def test_read_with_more_fingers_than_the_panel_knows_is_nil
    touch(10, 20, fingers: 0x0F)
    assert_nil @panel.read
  end

  def test_three_fingers_are_one_more_than_the_panel_knows
    touch(10, 20, fingers: 3)
    assert_nil @panel.read
  end

  def test_two_fingers_give_the_first
    touch(10, 20, fingers: 2)
    assert_equal [10, 20], @panel.read
  end

  def test_poll_fires_once_while_the_finger_stays
    touch(10, 20)
    touch(12, 22)
    assert_equal [10, 20], @panel.poll
    assert_nil @panel.poll
  end

  def test_poll_fires_again_after_the_finger_left
    touch(10, 20)
    lift
    touch(30, 40)
    assert_equal [10, 20], @panel.poll
    assert_nil @panel.poll
    assert_equal [30, 40], @panel.poll
  end

  class FailingReadI2C < FakeI2C
    def read(addr, len, *params)
      raise IOError, "read failed"
    end
  end

  def test_poll_raises_what_the_bus_read_raises
    panel = FT6336.new(FailingReadI2C.new)
    assert_raise(IOError) { panel.poll }
  end
end
