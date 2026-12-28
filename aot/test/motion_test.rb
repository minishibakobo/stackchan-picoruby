class MotionTest < Picotest::Test
  def picture(level)
    s = "\0" * 1200
    i = 0
    while i < 1200
      s.setbyte(i, level + i % 7)
      i += 1
    end
    s
  end

  def square(left, top, size = 4)
    s = picture(20)
    y = top
    while y < top + size
      x = left
      while x < left + size
        s.setbyte(y * 40 + x, 220)
        x += 1
      end
      y += 1
    end
    s
  end

  def test_the_same_picture_is_no_motion
    assert_equal 0, StackchanAot.motion(square(4, 8), square(4, 8), 25)
  end

  def test_a_square_moving_on_the_left_is_found_on_the_left
    found = StackchanAot.motion(square(4, 8), square(10, 8), 25)
    assert_equal 32, found >> 16
    assert_equal 8, (found >> 8) & 0xFF
    assert_equal 9, found & 0xFF
  end

  def test_a_square_moving_on_the_right_is_found_on_the_right
    found = StackchanAot.motion(square(28, 20), square(34, 20), 25)
    assert_equal 32, (found >> 8) & 0xFF
    assert_equal 21, found & 0xFF
  end

  def test_a_square_that_appears_or_leaves_counts_only_its_own_pixels
    assert_equal 16 * 65536 + 5 * 256 + 9, StackchanAot.motion(picture(20), square(4, 8), 25)
    assert_equal 16 * 65536 + 5 * 256 + 9, StackchanAot.motion(square(4, 8), picture(20), 25)
  end

  def test_the_whole_picture_brighter_or_darker_is_no_motion
    assert_equal 0, StackchanAot.motion(picture(20), picture(40), 0)
    assert_equal 0, StackchanAot.motion(picture(40), picture(20), 0)
  end

  def test_pictures_of_different_lengths_are_no_motion
    assert_equal 0, StackchanAot.motion(picture(20), picture(20) + "\xFF", 0)
    assert_equal 0, StackchanAot.motion("", "", 0)
  end
end
