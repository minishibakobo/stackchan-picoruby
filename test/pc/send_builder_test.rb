class SendBuilderTest < Picotest::Test
  def test_send_builder_keeps_one_frame_per_key_in_first_occurrence_order
    b = StackChan::Controller::SendBuilder.new
    b.face(:smile)
    b.led(:green, side: :both, mode: :solid)
    b.led(:red, side: :left, mode: :blink)
    b.head(yaw_left: 40, pitch_up: 10, time_ms: 300)
    expected = [
      { "F" => 1 },
      { "L" => 1, "R" => 0, "G" => 255, "B" => 0, "S" => "B", "M" => "s" },
      { "L" => 1, "R" => 255, "G" => 0, "B" => 0, "S" => "R", "M" => "b" },
      { "YL" => 40, "PU" => 10, "T" => 300 },
    ]
    assert_equal expected, b.to_frames
  end

  def test_send_builder_rewriting_an_earlier_key_keeps_its_first_position
    b = StackChan::Controller::SendBuilder.new
    b.face(:smile)
    b.led(:blue)
    b.face(:sad)
    assert_equal [{ "F" => 4 }, { "L" => 1, "R" => 0, "G" => 0, "B" => 255, "S" => "B", "M" => "s" }], b.to_frames
  end

  def test_send_builder_rejects_an_unknown_led_color
    assert_raise(ArgumentError) { StackChan::Controller::SendBuilder.new.led(:rgb) }
  end

  def test_error_hierarchy
    assert StackChan::Controller::TimeoutError.ancestors.include?(StackChan::Controller::Error)
    assert StackChan::Controller::DeviceError.ancestors.include?(StackChan::Controller::Error)
    assert StackChan::Controller::ConnectionError.ancestors.include?(StackChan::Controller::Error)
    assert StackChan::Controller::Busy.ancestors.include?(StackChan::Controller::ConnectionError)
    assert StackChan::Controller::Error.ancestors.include?(StandardError)
  end

  def head_error(**given)
    StackChan::Controller::SendBuilder.new.head(**given)
    nil
  rescue ArgumentError => e
    e.message
  end

  def test_the_head_goes_one_way_and_somewhere
    assert_equal "head: yaw_left and yaw_right are mutually exclusive", head_error(yaw_left: 1, yaw_right: 1)
    assert_equal "head needs yaw_left, yaw_right or pitch_up", head_error(time_ms: 100)
  end

  def head_frame(**given)
    b = StackChan::Controller::SendBuilder.new
    b.head(**given)
    b.to_frames[0]
  end

  def test_a_velocity_counts_only_without_a_time
    assert_equal({ "YR" => 5, "V" => 30 }, head_frame(yaw_right: 5, velocity: 30))
    assert_equal({ "PU" => 5, "T" => 200 }, head_frame(pitch_up: 5, time_ms: 200, velocity: 30))
    assert_equal({ "PU" => 5 }, head_frame(pitch_up: 5))
  end
end
