class CalibrationTest < Picotest::Test
  Calibration = StackChan::Controller::Calibration

  def test_the_median_is_the_middle_reading_or_the_lower_of_two
    assert_equal [7, 3, 5, 4], [[7], [9, 3], [9, 5, 1], [9, 4, 8, 1]].map { |values| Calibration.median(values) }
    assert_equal 3, Calibration.median([5, 1, 4, 2, 3])
  end

  def test_no_readings_have_no_median
    raised = nil
    begin
      Calibration.median([])
    rescue ArgumentError => e
      raised = e.message
    end
    assert_equal "median requires at least 1 value", raised
  end

  def poses(left, right)
    { forward: { yaw_raw: 482, pitch_raw: 633 }, left_max: { yaw_raw: left, pitch_raw: 633 },
      right_max: { yaw_raw: right, pitch_raw: 633 }, up_max: { yaw_raw: 482, pitch_raw: 337 },
      fwd_verify: { yaw_raw: 480, pitch_raw: 637 } }
  end

  def test_the_range_is_the_narrower_side_measured_from_the_front
    want = { servo_yaw_zero: 482, servo_pitch_zero: 633, yaw_range_raw: 290, pitch_range_raw: 296,
             forward_verify: { yaw_delta: -2, pitch_delta: 4 } }
    assert_equal want, Calibration.compute_anchors(poses(192, 782))
    assert_equal want, Calibration.compute_anchors(poses(182, 772))
  end

  def verdict(yaw, pitch) = Calibration.classify_verify({ yaw_delta: yaw, pitch_delta: pitch })

  def test_the_worse_axis_decides_at_3_and_10
    assert_equal [:pass, :warn, :warn, :fail], [3, 4, 10, 11].map { |delta| verdict(delta, 0) }
    assert_equal [:pass, :warn, :warn, :fail], [3, 4, 10, 11].map { |delta| verdict(1, -delta) }
  end

  def test_the_anchors_are_printed_in_every_format
    anchors = Calibration.compute_anchors(poses(192, 782))
    assert_equal "SERVO_YAW_ZERO   = 482\nSERVO_PITCH_ZERO = 633\nYAW_RANGE_RAW    = 290\nPITCH_RANGE_RAW  = 296\n",
                 Calibration.format(anchors, :ruby)
    assert_equal "SERVO_YAW_ZERO=482\nSERVO_PITCH_ZERO=633\nYAW_RANGE_RAW=290\nPITCH_RANGE_RAW=296\n",
                 Calibration.format(anchors, "env")
    read = JSON.parse(Calibration.format(anchors, :json))
    assert_equal [482, 633, 290, 296], %w[servo_yaw_zero servo_pitch_zero yaw_range_raw pitch_range_raw].map { |key| read[key] }
    assert_equal({ "yaw_delta" => -2, "pitch_delta" => 4 }, read["forward_verify"])
  end

  def parsed(frame)
    Calibration.parse_raw_detail(frame).values
  end

  def test_the_position_is_read_with_and_without_its_frame
    ["<yaw_raw:482,pitch_raw:633>\r\n", "<yaw_raw:482,pitch_raw:633>", "yaw_raw:482,pitch_raw:633\n"].each do |frame|
      assert_equal [482, 633], parsed(frame)
    end
  end

  def test_what_is_not_a_position_is_unknown
    assert_equal [nil, 633], parsed("<yaw_raw:unknown,pitch_raw:633>\n")
    ["", "\n", "<", "<>", "?\n", nil].each { |frame| assert_equal [nil, nil], parsed(frame) }
  end
end
