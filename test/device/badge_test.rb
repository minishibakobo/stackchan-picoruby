class BadgeTest < Picotest::Test
  DOT = [:draw_ellipse, [308, 11, 5, 5, 0xF800, { fill: true }]]
  GONE = [:draw_rect, [303, 6, 11, 11, 0x0000, { fill: true }]]

  def setup
    @display = FakeDisplay.new
    @led = FakeLed.new
    @badge = StackChan::Robot::Badge.new(display: @display, led: @led, x: 308, colour: 0xF800, lamp: 11, rgb: [40, 0, 0])
  end

  def test_the_dot_is_taken_away_to_its_last_pixel
    @badge.on
    @badge.off
    assert_equal [DOT, GONE], @display.calls
    assert_equal [[:lamp, [11, [40, 0, 0]]], [:lamp, [11, nil]]], @led.calls
  end

  def test_only_a_change_draws
    @badge.off
    2.times { @badge.on }
    2.times { @badge.off }
    @badge.on
    assert_equal [DOT, GONE, DOT], @display.calls
  end
end
