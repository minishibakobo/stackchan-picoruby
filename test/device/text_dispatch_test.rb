class TextDispatchTest < Picotest::Test
  class NullSink
    def write(_frame); end
  end

  def setup
    @display = FakeDisplay.new
    @led     = FakeLed.new
    @dispatcher = RobotTables.dispatcher(
      display: @display, led: @led, stdout: NullSink.new
    )
  end

  def names; @display.calls.map(&:first); end

  def test_handle_text_clears_band_then_draws_text
    @dispatcher.handle({ "text" => "こんにちは" })
    clear = @display.calls.find { |c| c.first == :draw_rect }
    assert(clear)
    _x, y, _w, _h, _color, opts = clear.last
    assert_equal StackChan::Robot::Dispatcher::SUBTITLE_BAND_Y, y
    assert_equal true, opts[:fill]
    txt = @display.calls.find { |c| c.first == :draw_text }
    assert(txt)
    assert_equal "こんにちは", txt.last[2]
  end

  def test_handle_text_with_a_face_draws_the_text_and_the_eyes
    @dispatcher.handle({ "F" => "1", "text" => "やあ" })
    assert(names.include?(:draw_text))
    assert(@display.calls.any? { |c| c.first == :draw_ellipse })
  end

  def test_handle_text_truncates_to_band_capacity
    long = "あ" * 50
    @dispatcher.handle({ "text" => long })
    txt = @display.calls.find { |c| c.first == :draw_text }
    assert_equal("あ" * StackChan::Robot::Dispatcher::SUBTITLE_MAX_CHARS, txt.last[2])
  end

  def test_a_line_break_is_drawn_as_a_space
    @dispatcher.handle({ "text" => "a\nb\rc" })
    assert_equal "a b c", @display.calls.find { |c| c.first == :draw_text }.last[2]
  end

  def test_face_draw_clears_only_face_region_not_band
    StackChan::Robot::Face.new.draw(@display)
    assert_false(@display.calls.any? { |c| c.first == :fill })
    clear = @display.calls.find { |c| c.first == :draw_rect && c.last[1] == 0 }
    assert(clear)
    _x, _y, _w, h, _color, opts = clear.last
    assert_equal true, opts[:fill]
    assert(h <= StackChan::Robot::Dispatcher::SUBTITLE_BAND_Y)
  end

  def test_the_subtitle_is_white_on_a_black_band_below_the_face
    assert_equal true, @dispatcher.robot_handle.text("あ" * 20)
    assert_equal [[:draw_rect, [0, 200, 320, 40, 0x0000, { fill: true }]],
                  [:draw_text, [4, 212, "あ" * 19, { font: "go16", scale: 1, fg: 0xFFFF, bg: 0x0000 }]]], @display.calls
  end

  def test_no_text_is_false_and_draws_nothing
    assert_equal false, @dispatcher.robot_handle.text(nil)
    assert_equal [], @display.calls
  end
end
