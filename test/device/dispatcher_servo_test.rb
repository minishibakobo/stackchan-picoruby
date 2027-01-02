class DispatcherServoTest < Picotest::Test
  class FakeServo
    attr_reader :writes
    attr_accessor :next_read
    def initialize; @writes = []; @next_read = 0; end
    def write_pos(pos, time_ms:, speed:); @writes << [pos, time_ms, speed]; end
    def read_pos; @next_read; end
  end

  class MiniSink
    attr_reader :writes
    def initialize; @writes = []; end
    def write(b); @writes << b; end
  end

  def setup
    @display = FakeDisplay.new
    @led     = FakeLed.new
    @stdout  = MiniSink.new
    @yaw_servo   = FakeServo.new
    @pitch_servo = FakeServo.new
    @head    = StackChan::Robot::Head.new(@yaw_servo, @pitch_servo)
    @disp    = RobotTables.dispatcher(
      display: @display, led: @led, stdout: @stdout, head: @head
    )
  end

  def test_YL50_PU50_writes_yaw_482_minus_150_and_pitch_633_plus_148
    @yaw_servo.next_read = 332
    @pitch_servo.next_read = 781
    @disp.handle({ "YL" => "50", "PU" => "50", "T" => "2000" })
    assert_equal [[332, 2000, 0]], @yaw_servo.writes
    assert_equal [[781, 2000, 0]], @pitch_servo.writes
  end

  def test_YR50_writes_yaw_above_the_forward_zero_opposite_to_YL
    @disp.handle({ "YR" => "50", "T" => "1000" })
    assert_equal [[632, 1000, 0]], @yaw_servo.writes
  end

  def test_YR_read_back_reports_YR_actual
    @yaw_servo.next_read   = 632
    @pitch_servo.next_read = 633
    @disp.handle({ "YR" => "50" })
    assert_equal "<YR_actual:50,PU_actual:0>\n", @stdout.writes[1]
  end

  def test_servo_frame_emits_ack_byte_then_detail_frame
    @yaw_servo.next_read = 332
    @pitch_servo.next_read = 781
    @disp.handle({ "YL" => "50", "PU" => "50" })
    assert_equal ".\n", @stdout.writes[0]
    assert_equal "<YL_actual:50,PU_actual:50>\n", @stdout.writes[1]
  end

  def test_servo_frame_with_nil_yaw_read_acks_and_reports_YL_actual_unknown
    @yaw_servo.next_read   = nil
    @pitch_servo.next_read = 781
    @disp.handle({ "YL" => "50", "PU" => "50" })
    assert_equal ".\n", @stdout.writes[0]
    assert_equal "<YL_actual:unknown,PU_actual:50>\n", @stdout.writes[1]
  end

  def test_servo_frame_with_both_nil_axis_is_both
    @yaw_servo.next_read   = nil
    @pitch_servo.next_read = nil
    @disp.handle({ "YL" => "50", "PU" => "50" })
    assert_equal "<YL_actual:unknown,PU_actual:unknown>\n", @stdout.writes[1]
  end

  def test_servo_frame_with_only_yaw_specified_still_reports_both_actuals
    @yaw_servo.next_read   = nil
    @pitch_servo.next_read = 633
    @disp.handle({ "YL" => "50" })
    assert_equal "<YL_actual:unknown,PU_actual:0>\n", @stdout.writes[1]
  end

  def test_mixed_face_and_servo_frame_dispatches_both
    @yaw_servo.next_read = 332
    @pitch_servo.next_read = 781
    @disp.handle({ "F" => "0", "YL" => "50", "PU" => "50" })
    assert @display.calls.any? { |c| c.first == :draw_ellipse }
    assert_equal [[332, 0, 0]], @yaw_servo.writes
    assert_equal [[781, 0, 0]], @pitch_servo.writes
  end

  def test_servo_frame_with_an_unknown_face_answers_error_and_no_detail
    @disp.handle({ "F" => "9", "YL" => "50" })
    assert_equal ["?\n"], @stdout.writes
  end

  def test_servo_frame_without_head_acks_and_reports_both_axes_unknown
    disp = RobotTables.dispatcher(
      display: @display, led: @led, stdout: @stdout, head: nil
    )
    disp.handle({ "YL" => "50" })
    assert_equal ".\n", @stdout.writes[0]
    assert_equal "<YL_actual:unknown,PU_actual:unknown>\n", @stdout.writes[1]
  end

  class TorqueHead < StackChan::Robot::Head
    attr_reader :torques
    def enable_torque(on); (@torques ||= []) << on; end
  end

  def dispatcher(head)
    RobotTables.dispatcher(display: @display, led: @led, stdout: @stdout, head: head)
  end

  def answers(frame, disp = @disp)
    @stdout.writes.clear
    disp.handle(frame)
    @stdout.writes.dup
  end

  def test_torque_reaches_the_head
    head = TorqueHead.new(@yaw_servo, @pitch_servo)
    disp = dispatcher(head)
    answers({ "torque" => "on" }, disp)
    answers({ "torque" => "off" }, disp)
    assert_equal ["?\n"], answers({ "torque" => "loose" }, disp)
    assert_equal [true, false], head.torques
  end

  def test_the_selftest_moves_the_head_then_answers_where_it_is
    @yaw_servo.next_read = 482
    @pitch_servo.next_read = 633
    assert_equal [".\n", "<YR_actual:0,PU_actual:0>\n"], answers({ "selftest" => "run" })
    assert_equal [492, 472, 482], @yaw_servo.writes.map(&:first)
  end

  def test_a_selftest_that_is_not_run_or_has_no_head_moves_nothing
    assert_equal ["?\n"], answers({ "selftest" => "stop" })
    assert_equal [], @yaw_servo.writes
    assert_equal ["?\n"], answers({ "selftest" => "run" }, dispatcher(nil))
  end

  def test_read_pos_answers_the_raw_positions
    @yaw_servo.next_read = 332
    @pitch_servo.next_read = 781
    assert_equal [".\n", "<yaw_raw:332,pitch_raw:781>\n"], answers({ "read" => "pos" })
    @yaw_servo.next_read = nil
    assert_equal [".\n", "<yaw_raw:unknown,pitch_raw:781>\n"], answers({ "read" => "pos" })
    @yaw_servo.next_read = 332
    @pitch_servo.next_read = nil
    assert_equal [".\n", "<yaw_raw:332,pitch_raw:unknown>\n"], answers({ "read" => "pos" })
  end

  def test_read_answers_question_mark_for_anything_but_pos_and_without_a_head
    assert_equal ["?\n"], answers({ "read" => "load" })
    assert_equal ["?\n"], answers({ "read" => "pos" }, dispatcher(nil))
  end

  def detail(yaw, pitch)
    @yaw_servo.next_read = yaw
    @pitch_servo.next_read = pitch
    answers({ "YR" => "0" })[1]
  end

  def test_the_ends_of_both_axes_read_back_as_100
    assert_equal "<YR_actual:100,PU_actual:100>\n", detail(782, 929)
    assert_equal "<YL_actual:100,PU_actual:0>\n", detail(182, 600)
    assert_equal "<YR_actual:0,PU_actual:0>\n", detail(482, 633)
  end

  def test_turning_stops_at_the_ends_and_goes_on_from_there
    handle = @disp.robot_handle
    assert_equal true, handle.turn(101, time: 300)
    assert_equal true, handle.turn(-40)
    assert_equal true, handle.turn(-161, time: 200)
    assert_equal true, handle.turn(-70)
    assert_equal true, handle.turn(100)
    assert_equal [[782, 300, 0], [662, 0, 0], [182, 200, 0], [182, 0, 0], [482, 0, 0]], @yaw_servo.writes
    assert_equal [], @pitch_servo.writes
    assert_equal 5, @disp.head_moves
  end

  def test_a_robot_without_a_head_says_that_it_turned
    disp = dispatcher(nil)
    assert_equal [true, 1], [disp.robot_handle.head(yaw_left: 10), disp.head_moves]
  end

  def test_answers_go_back_to_the_link_after_one_went_elsewhere
    elsewhere = MiniSink.new
    @disp.handle_to({ "F" => "1" }, elsewhere)
    assert_equal [], @stdout.writes
    @disp.handle({ "F" => "2" })
    assert_equal [[".\n"], [".\n"]], [elsewhere.writes, @stdout.writes]
  end

  def test_what_went_wrong_in_a_frame_is_printed
    said = []
    disp = RobotTables.dispatcher(display: @display, led: @led, stdout: @stdout,
                                  frame_handlers: { "X" => ->(_r, _v) { raise IOError, "led" } })
    disp.define_singleton_method(:puts) { |line| said << line }
    disp.handle({ "X" => "1" })
    assert_equal ["[application] dispatch error: IOError: led"], said
  end
end
