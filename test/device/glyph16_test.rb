class Glyph16Test < Picotest::Test
  def test_every_row_of_a_glyph_reaches_the_kernel_in_its_place
    rows = (0..15).map { |row| 0x8000 >> row }
    diagonal = (0..15).map { |y| (0..15).map { |x| x == y ? "\x12\x34" : "\x56\x78" }.join }.join
    assert_equal diagonal, glyph16(16, 0x1234, 0x5678, *rows)
  end
end
