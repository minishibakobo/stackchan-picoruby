class FaceNeutralTest < Picotest::Test
  def setup; @display = FakeDisplay.new; end

  def test_neutral_draw_sequence
    StackChan::Robot::Face.new.draw(@display)
    methods = @display.calls.map(&:first)
    assert_equal [:draw_rect, :draw_ellipse, :draw_ellipse, :draw_line, :draw_line], methods
  end
end

class FaceSadTest < Picotest::Test
  def setup; @display = FakeDisplay.new; end

  def test_sad_corners_droop_below_center
    StackChan::Robot::Face.new(mouth: -8).draw_mouth(@display)
    assert_equal [135, 148, 160, 140, ILI9342::Color::WHITE], @display.calls[0].last
    assert_equal [160, 140, 185, 148, ILI9342::Color::WHITE], @display.calls[1].last
  end
end

class FaceAngryTest < Picotest::Test
  def setup; @display = FakeDisplay.new; end

  def test_angry_draw_sequence
    StackChan::Robot::Face.new(brows: :angry).draw(@display)
    methods = @display.calls.map(&:first)
    assert_equal [:draw_rect, :draw_ellipse, :draw_ellipse, :draw_line, :draw_line, :draw_line, :draw_line], methods
  end
end

class FaceClosedTest < Picotest::Test
  def setup; @display = FakeDisplay.new; end

  def test_closed_face_clears_the_face_region_first_then_draws_two_eye_lines_and_no_ellipse
    StackChan::Robot::Face.new(eyes: :closed, mouth: :none).draw(@display)
    assert_equal :draw_rect, @display.calls.first[0]
    assert_false(@display.calls.any? { |c| c[0] == :draw_ellipse })
    line_calls = @display.calls.select { |c| c[0] == :draw_line }
    assert_equal 2, line_calls.length
  end
end

class FaceRedrawEyesClosedTest < Picotest::Test
  def setup; @display = FakeDisplay.new; end

  def test_redraw_eyes_closed_clears_each_eye_region_and_draws_two_eye_lines_without_a_fill
    face = StackChan::Robot::Face.new
    face.redraw_eyes_closed(@display)
    assert_false(@display.calls.any? { |c| c[0] == :fill })
    rect_calls = @display.calls.select { |c| c[0] == :draw_rect }
    line_calls = @display.calls.select { |c| c[0] == :draw_line }
    f = StackChan::Robot::Face
    assert_equal [f::EYE_LEFT_CX, f::EYE_RIGHT_CX].map { |x| [x - f::EYE_REGION_HALF_W, f::EYE_LEFT_CY - f::EYE_REGION_HALF_H, f::EYE_REGION_HALF_W * 2, f::EYE_REGION_HALF_H * 2] },
                 rect_calls.map { |c| c[1][0, 4] }
    assert_equal 2, line_calls.length
  end
end

class FaceFeatureBandsTest < Picotest::Test
  def faces
    [
      StackChan::Robot::Face.new,
      StackChan::Robot::Face.new(mouth: 8),
      StackChan::Robot::Face.new(mouth: 18),
      StackChan::Robot::Face.new(mouth: :open),
      StackChan::Robot::Face.new(mouth: -8),
      StackChan::Robot::Face.new(brows: :angry),
      StackChan::Robot::Face.new(eyes: :closed, mouth: :none),
    ]
  end

  def bands
    f = StackChan::Robot::Face
    [[f::EYE_BAND_X,   f::EYE_BAND_Y,   f::EYE_BAND_W,   f::EYE_BAND_H],
     [f::MOUTH_BAND_X, f::MOUTH_BAND_Y, f::MOUTH_BAND_W, f::MOUTH_BAND_H]]
  end

  def box(call)
    kind, a = call
    case kind
    when :draw_ellipse then [a[0] - a[2], a[1] - a[3], a[0] + a[2], a[1] + a[3]]
    when :draw_line    then [[a[0], a[2]].min, [a[1], a[3]].min, [a[0], a[2]].max, [a[1], a[3]].max]
    when :draw_rect    then [a[0], a[1], a[0] + a[2] - 1, a[1] + a[3] - 1]
    end
  end

  def inside_a_band?(b)
    bands.each do |x, y, w, h|
      return true if b[0] >= x && b[1] >= y && b[2] <= x + w - 1 && b[3] <= y + h - 1
    end
    false
  end

  def test_every_face_paints_only_inside_the_bands_redraw_clears
    faces.each do |face|
      display = FakeDisplay.new
      face.draw_features(display)
      display.calls.each do |call|
        b = box(call)
        assert_true inside_a_band?(b)
      end
    end
  end

  def test_redraw_clears_both_bands_before_painting
    display = FakeDisplay.new
    StackChan::Robot::Face.new(brows: :angry).redraw(display)
    cleared = display.calls[0, 2].map { |c| c.last[0, 4] }
    assert_equal bands, cleared
  end
end

class FaceArgumentValidationTest < Picotest::Test
  def test_unknown_key_raises_argument_error
    assert_raise(ArgumentError) { StackChan::Robot::Face.new(bogus: 1) }
  end

  def test_bad_eyes_value_raises_argument_error
    assert_raise(ArgumentError) { StackChan::Robot::Face.new(eyes: :sideways) }
  end

  def test_bad_mouth_value_raises_argument_error
    assert_raise(ArgumentError) { StackChan::Robot::Face.new(mouth: "8") }
  end

  def test_bad_brows_value_raises_argument_error
    assert_raise(ArgumentError) { StackChan::Robot::Face.new(brows: :sad) }
  end
end

class FaceOnTheScreenTest < Picotest::Test
  EYE_BAND   = [:draw_rect, [92, 80, 136, 26, 0x0000, { fill: true }]]
  MOUTH_BAND = [:draw_rect, [133, 120, 54, 34, 0x0000, { fill: true }]]
  EYE_BOXES  = [[:draw_rect, [104, 94, 12, 12, 0x0000, { fill: true }]], [:draw_rect, [204, 94, 12, 12, 0x0000, { fill: true }]]]

  def drawn
    display = FakeDisplay.new
    yield StackChan::Robot::Face.new, display
    display.calls
  end

  def test_redraw_clears_the_eyes_and_the_mouth
    assert_equal [EYE_BAND, MOUTH_BAND], drawn { |face, display| face.redraw(display) }[0, 2]
  end

  def test_the_mouth_opens_with_the_loudness
    mouths = [0, 1, 5].map { |loudness| drawn { |face, display| face.redraw_mouth_open(display, loudness, 5) } }
    assert_equal [[MOUTH_BAND, [:draw_rect, [148, 139, 24, 2, 0xFFFF, { fill: true }]]],
                  [MOUTH_BAND, [:draw_rect, [148, 137, 24, 6, 0xFFFF, { fill: true }]]],
                  [MOUTH_BAND, [:draw_rect, [148, 128, 24, 24, 0xFFFF, { fill: true }]]]], mouths
  end

  def test_a_blink_clears_each_eye_before_it_draws
    assert_equal EYE_BOXES, drawn { |face, display| face.redraw_eyes_closed(display) }[0, 2]
    assert_equal EYE_BOXES, drawn { |face, display| face.redraw_eyes_open(display) }[0, 2]
  end
end
