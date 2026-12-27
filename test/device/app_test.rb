class AppTest < Picotest::Test
  class AppTouch
    attr_accessor :next_zone

    def initialize
      @next_zone = nil
    end

    def poll
      z = @next_zone
      @next_zone = nil
      z
    end
  end

  class AppSpeaker
    attr_accessor :volume_db
  end

  class AppSink
    attr_reader :writes
    def initialize; @writes = []; end
    def write(b); @writes << b; end
  end

  GOLDEN_DIR = File.join(ENV["STACKCHAN_REPO_ROOT"].to_s, "spec", "golden")

  def setup
    StackchanVoice.reset
    StackchanStream.reset
    @display  = FakeDisplay.new
    @led      = FakeLed.new
    @touch    = AppTouch.new
    @panel    = AppTouch.new
    @stdout   = AppSink.new
    @wiring = RobotApp.robot.wire(
      display: @display, led: @led, touch: @touch, screen: @panel, speaker: AppSpeaker.new,
      stdout: @stdout
    )
  end

  def dump_of(&draw)
    display = FakeDisplay.new
    draw.call(display)
    FaceGoldenHash.canonical_dump(display.calls)
  end

  def flashes
    @led.calls.select { |c| c.first == :flash_side }.map(&:last)
  end

  def assert_face_drawn(name)
    expected = FaceGoldenHash::FACE_CASES[name]
    assert_equal File.read(File.join(GOLDEN_DIR, "face_#{name}.dump")),
                 FaceGoldenHash.compute_dump(@wiring.dispatcher.current_face)
    assert_equal dump_of { |d| expected.redraw(d) }, FaceGoldenHash.canonical_dump(@display.calls)
  end

  def assert_face_drawn_first(name)
    assert_equal FaceGoldenHash::FACE_CASES[name].mouth, @wiring.dispatcher.current_face.mouth
    want = dump_of { |d| FaceGoldenHash::FACE_CASES[name].redraw(d) }
    assert_true FaceGoldenHash.canonical_dump(@display.calls).start_with?(want)
  end

  def test_the_app_file_evaluates_to_a_robot
    assert_equal StackChan::Robot, RobotApp.robot.class
  end

  def test_the_app_releases_an_idle_central_after_15_s
    assert_equal 15_000, RobotApp.robot.release_after
  end

  def test_face_index_0_draws_neutral
    @wiring.dispatcher.handle({ "F" => "0" })
    assert_face_drawn(:neutral)
  end

  def test_face_index_1_draws_smile
    @wiring.dispatcher.handle({ "F" => "1" })
    assert_face_drawn(:smile)
  end

  def test_face_index_2_draws_joy
    @wiring.dispatcher.handle({ "F" => "2" })
    assert_face_drawn(:joy)
  end

  def test_face_index_3_draws_surprised
    @wiring.dispatcher.handle({ "F" => "3" })
    assert_face_drawn(:surprised)
  end

  def test_face_index_4_draws_sad
    @wiring.dispatcher.handle({ "F" => "4" })
    assert_face_drawn(:sad)
  end

  def test_face_index_5_draws_angry
    @wiring.dispatcher.handle({ "F" => "5" })
    assert_face_drawn(:angry)
  end

  def test_face_index_6_is_not_defined
    @wiring.dispatcher.handle({ "F" => "6" })
    assert_equal ["?\n"], @stdout.writes
  end

  def test_the_closed_face_matches_its_golden
    assert @wiring.dispatcher.show_face(:closed)
    assert_face_drawn(:closed)
  end

  def test_each_touch_is_answered_by_the_robots_own_voice
    now = 0
    [0, 1, 2].each do |zone|
      @touch.next_zone = zone
      @wiring.ticker.tick(now += 1000)
      StackchanVoice.state = StackchanVoice::DONE
    end
    assert_equal ["わっ、びっくりした。", "もう、おこるよ。", "そこはさみしいな。"], StackchanVoice.said
  end

  def test_a_touch_while_the_robot_speaks_is_still_shown
    @touch.next_zone = 0
    @wiring.ticker.tick(1000)
    @touch.next_zone = 1
    @wiring.ticker.tick(2000)
    assert_equal 1, StackchanVoice.said.size
    assert_equal [0, 1], @wiring.remote.touches
  end

  def test_back_touch_draws_surprised_and_flashes_both_green
    @touch.next_zone = 0
    @wiring.ticker.tick(0)
    assert_face_drawn_first(:surprised)
    assert_equal [[:both, 0, 60, 0, 300]], flashes
    assert_equal [0], @wiring.remote.touches
  end

  def test_right_touch_draws_angry_and_flashes_right_red
    @touch.next_zone = 1
    @wiring.ticker.tick(0)
    assert_face_drawn_first(:angry)
    assert_equal [[:right, 60, 0, 0, 300]], flashes
    assert_equal [1], @wiring.remote.touches
  end

  def test_left_touch_draws_sad_and_flashes_left_blue
    @touch.next_zone = 2
    @wiring.ticker.tick(0)
    assert_face_drawn_first(:sad)
    assert_equal [[:left, 0, 0, 60, 300]], flashes
    assert_equal [2], @wiring.remote.touches
  end

  def awake
    @wiring.dispatcher.show_face(:neutral)
    @display.calls.clear
    FaceGoldenHash::FACE_CASES[:neutral]
  end

  def test_a_tap_on_the_eyes_closes_them_for_300_ms
    neutral = awake
    @panel.next_zone = [110, 100]
    @wiring.ticker.tick(0)
    assert_equal dump_of { |d| neutral.redraw_eyes_closed(d) }, FaceGoldenHash.canonical_dump(@display.calls)
    @display.calls.clear
    @wiring.ticker.tick(299)
    assert_equal [], @display.calls
    @wiring.ticker.tick(300)
    assert_equal dump_of { |d| neutral.redraw_eyes_open(d) }, FaceGoldenHash.canonical_dump(@display.calls)
  end

  def test_a_tap_beside_the_eyes_draws_smile_and_reaches_the_controller
    @panel.next_zone = [20, 220]
    @wiring.ticker.tick(0)
    assert_face_drawn(:smile)
    assert_equal [[20, 220]], @wiring.remote.touches
    assert_equal [], StackchanVoice.said
  end

  class AppServo
    attr_reader :writes
    def initialize; @writes = []; end
    def write_pos(pos, time_ms:, speed:); @writes << pos; end
  end

  def test_motion_turns_the_head_towards_it_from_where_it_looks
    yaw = AppServo.new
    robot = RobotApp.robot
    w = robot.wire(display: @display, led: @led, head: StackChan::Robot::Head.new(yaw, AppServo.new), stdout: @stdout)
    look = robot.motion_handlers[0]
    look.call(w.handle, -50, 60)
    look.call(w.handle, -50, 60)
    look.call(w.handle, 100, 60)
    assert_equal [482 - 15 * 3, 482 - 30 * 3, 482], yaw.writes
  end

  def test_the_head_does_not_turn_past_its_end
    yaw = AppServo.new
    robot = RobotApp.robot
    w = robot.wire(display: @display, led: @led, head: StackChan::Robot::Head.new(yaw, AppServo.new), stdout: @stdout)
    w.handle.head(yaw_right: 90)
    robot.motion_handlers[0].call(w.handle, 100, 60)
    assert_equal 482 + 300, yaw.writes.last
  end

  def test_a_refused_move_does_not_change_where_the_head_turns_from
    yaw = AppServo.new
    w = RobotApp.robot.wire(display: @display, led: @led, head: StackChan::Robot::Head.new(yaw, AppServo.new), stdout: @stdout)
    assert_false w.handle.head(yaw_right: 50, pitch_up: 101)
    w.dispatcher.turn_head(10, 0)
    assert_equal [482 + 30], yaw.writes
  end

  def test_blink_closes_at_5000_ms_and_reopens_150_ms_later
    neutral = awake
    @wiring.ticker.tick(0)
    @wiring.ticker.tick(4999)
    assert_equal [], @display.calls
    @wiring.ticker.tick(5000)
    assert_equal dump_of { |d| neutral.redraw_eyes_closed(d) }, FaceGoldenHash.canonical_dump(@display.calls)
    @display.calls.clear
    @wiring.ticker.tick(5149)
    assert_equal [], @display.calls
    @wiring.ticker.tick(5150)
    assert_equal dump_of { |d| neutral.redraw_eyes_open(d) }, FaceGoldenHash.canonical_dump(@display.calls)
  end

  def test_eyes_closed_since_the_boot_stay_closed_through_a_blink
    @wiring.ticker.tick(0)
    @wiring.ticker.tick(5000)
    @wiring.ticker.tick(5150)
    assert_true @display.calls.size > 0
    assert_equal [], @display.calls.select { |c| c.first == :draw_ellipse }
  end
end
