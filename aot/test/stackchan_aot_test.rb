# The kernels as plain Ruby: what spinel compiles is checked here first.
class StackchanAotTest < Picotest::Test
  def hex(s)
    s.unpack("H*")[0]
  end

  def test_glyph16_is_msb_first_fg_where_set_big_endian
    rows = [0b1000000000000001] + [0] * 15
    cell = StackchanAot.glyph16(16, 0xF800, 0x001F, *rows)
    assert_equal 512, cell.bytesize
    assert_equal "f800" + "001f" * 14 + "f800", hex(cell.byteslice(0, 32))
    assert_equal "001f" * 16, hex(cell.byteslice(32, 32))
  end
end
