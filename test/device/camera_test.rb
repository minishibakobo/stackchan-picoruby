class CameraTest < Picotest::Test
  STILL = "\x40" * 1200

  class FailingI2C
    def write(addr, *data)
      raise IOError, "I2C write failed"
    end
  end

  def setup
    StackchanCamera.reset
    @i2c     = FakeI2C.new
    @display = FakeDisplay.new
    @led     = FakeLed.new
    @moved   = []
    @now     = 0
    @wiring  = wire
    @remote  = @wiring.remote
  end

  def wire(i2c: @i2c, &more)
    robot = StackChan.robot do |bot|
      bot.face :neutral
      bot.face :closed, eyes: :closed, mouth: :none
      more ? more.call(bot) : bot.on_motion { |_r, x, amount| @moved << [x, amount] }
    end
    robot.wire(display: @display, led: @led, camera: i2c, stdout: nil)
  end

  def tick(ms = 50)
    @now += ms
    @wiring.ticker.tick(@now)
  end

  def ticks(ms)
    left = ms / 50
    while left > 0
      tick
      left -= 1
    end
  end

  def picture_with_a_square(left, side: 8, lift: 0)
    picture = (0x40 + lift).chr * 1200
    row = 10
    while row < 10 + side
      column = left
      while column < left + side
        picture.setbyte(row * 40 + column, 0xC0)
        column += 1
      end
      row += 1
    end
    picture
  end

  def camera_calls(name)
    StackchanCamera.calls.select { |c| c[0] == name }
  end

  def dots
    @display.calls.select { |c| c[0] == :draw_ellipse && c[1][4] == 0xF800 }.size
  end

  def lamps
    @led.calls.select { |c| c[0] == :lamp }.map { |c| c[1] }
  end

  def test_nothing_touches_the_camera_until_someone_asks
    ticks(1000)
    assert_equal false, @remote.camera_stop
    assert_equal [], StackchanCamera.calls
    assert_equal [], @i2c.writes
    assert_equal 0, dots
  end

  def test_start_takes_the_sensor_out_of_reset_and_keeps_the_display_running
    assert_equal true, @remote.camera_start
    assert_equal [[0x58, [0x03, 0b10000010]], [0x58, [0x03, 0b10000011]]], @i2c.writes
    assert_equal [[:start, 200]], StackchanCamera.calls
  end

  def test_the_dot_and_the_lamp_are_on_from_the_start_until_the_camera_is_off
    @remote.camera_start
    assert_equal 1, dots
    assert_equal [[11, [40, 0, 0]]], lamps
    StackchanCamera.state = :on
    tick
    @remote.camera_stop
    tick
    assert_equal 1, lamps.size
    StackchanCamera.state = :off
    @display.calls.clear
    tick
    assert_equal [[11, [40, 0, 0]], [11, nil]], lamps
    assert_equal [:draw_rect], @display.calls.map(&:first)
    assert_equal [0x58, [0x03, 0b10000010]], @i2c.writes.last
  end

  def test_a_camera_that_went_off_takes_the_sensor_out_of_reset_again
    @remote.camera_start
    @remote.camera_stop
    StackchanCamera.state = :off
    tick
    @i2c.writes.clear
    assert_equal true, @remote.camera_start
    assert_equal [[0x58, [0x03, 0b10000010]], [0x58, [0x03, 0b10000011]]], @i2c.writes
  end

  def test_the_camera_stops_by_itself_30_s_after_the_last_request
    @remote.camera_start
    StackchanCamera.state = :on
    ticks(29_000)
    @remote.camera_start
    ticks(29_900)
    assert_equal [], camera_calls(:stop)
    ticks(200)
    assert_equal [[:stop]], camera_calls(:stop)
  end

  def test_the_time_to_run_can_be_asked_for_up_to_ten_minutes
    @remote.camera_start(60)
    StackchanCamera.state = :on
    ticks(59_900)
    assert_equal [], camera_calls(:stop)
    ticks(200)
    assert_equal 1, camera_calls(:stop).size
    assert_equal true, @remote.camera_start(600)
    assert_equal false, @remote.camera_start(601)
    assert_equal false, @remote.camera_start(0)
  end

  def test_a_photo_waits_a_second_for_the_exposure
    StackchanCamera.develops("j" * 5000)
    assert_equal true, @remote.camera_shoot
    assert_equal 0, @remote.camera_size
    StackchanCamera.state = :on
    ticks(1000)
    assert_equal [], camera_calls(:shoot)
    assert_equal 0, @remote.camera_size
    ticks(100)
    assert_equal [[:shoot, 60]], camera_calls(:shoot)
    assert_equal 5000, @remote.camera_size
    assert_equal ["j" * 2048, "j" * 2048, "j" * 904, ""], [0, 2048, 4096, 5000].map { |at| @remote.camera_part(at) }
  end

  def test_a_photo_asked_for_while_the_camera_stops_is_taken
    @remote.camera_start
    StackchanCamera.state = :on
    tick
    @remote.camera_stop
    StackchanCamera.develops("j" * 100)
    assert_equal true, @remote.camera_shoot
    assert_equal 0, @remote.camera_size
    StackchanCamera.state = :on
    ticks(1100)
    assert_equal 100, @remote.camera_size
  end

  def test_a_camera_whose_lamp_did_not_answer_still_stops_after_30_s
    @led.broken = true
    begin
      @remote.camera_start
    rescue IOError
      @led.broken = false
    end
    StackchanCamera.state = :on
    ticks(30_100)
    assert_equal 1, camera_calls(:stop).size
  end

  def test_a_lamp_that_does_not_answer_does_not_keep_the_sensor_running
    @remote.camera_start
    StackchanCamera.state = :on
    tick
    @remote.camera_stop
    StackchanCamera.state = :off
    @led.broken = true
    tick
    assert_equal [0x58, [0x03, 0b10000010]], @i2c.writes.last
  end

  def test_a_photo_still_being_made_has_the_size_0
    @remote.camera_shoot(80)
    StackchanCamera.state = :on
    ticks(1100)
    StackchanCamera.state = :shooting
    assert_equal 0, @remote.camera_size
    assert_equal [[:shoot, 80]], camera_calls(:shoot)
  end

  def test_a_camera_that_is_still_starting_has_the_size_0
    @remote.camera_start
    StackchanCamera.state = :starting
    assert_equal 0, @remote.camera_size
  end

  def test_a_photo_that_failed_has_the_size_minus_1
    @remote.camera_shoot
    StackchanCamera.state = :on
    ticks(1100)
    assert_equal(-1, @remote.camera_size)
    StackchanCamera.state = :failed
    assert_equal(-1, @remote.camera_size)
  end

  def test_a_sensor_that_does_not_start_is_switched_off_again
    @remote.camera_start
    StackchanCamera.state = :failed
    tick
    assert_equal 1, camera_calls(:stop).size
    StackchanCamera.state = :off
    tick
    assert_equal [11, nil], lamps.last
  end

  def test_a_square_that_moves_on_the_left_is_reported_left_of_the_middle
    @remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    ticks(200)
    StackchanCamera.thumbnail = picture_with_a_square(2)
    ticks(200)
    assert_equal 1, @moved.size
    assert_true @moved[0][0] < -50
    assert_equal 64, @moved[0][1]
  end

  def test_pictures_are_compared_every_200_ms
    @remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    tick
    StackchanCamera.thumbnail = picture_with_a_square(2)
    ticks(150)
    assert_equal [], @moved
    tick
    assert_equal 1, @moved.size
  end

  def test_a_picture_that_only_gets_brighter_is_no_motion
    @remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    ticks(200)
    StackchanCamera.thumbnail = "\x60" * 1200
    ticks(400)
    assert_equal [], @moved
  end

  def test_a_few_noisy_cells_are_no_motion
    @remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    ticks(200)
    StackchanCamera.thumbnail = picture_with_a_square(2, side: 3)
    ticks(200)
    assert_equal [], @moved
  end

  def test_motion_is_ignored_for_800_ms_after_the_head_moved
    @remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    ticks(200)
    @wiring.handle.head(yaw_left: 30)
    StackchanCamera.thumbnail = picture_with_a_square(2)
    ticks(600)
    StackchanCamera.thumbnail = picture_with_a_square(20)
    ticks(200)
    assert_equal [], @moved
    ticks(200)
    StackchanCamera.thumbnail = picture_with_a_square(30)
    ticks(200)
    assert_equal 1, @moved.size
    assert_true @moved[0][0] > 0
  end

  def test_without_a_motion_handler_the_thumbnails_are_left_alone
    @wiring = wire { |_bot| nil }
    @wiring.remote.camera_start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = :never_read
    ticks(1000)
    assert_equal [], @moved
  end

  def test_an_expander_that_does_not_answer_leaves_the_camera_off
    remote = wire(i2c: FailingI2C.new).remote
    raised = nil
    begin
      remote.camera_start
    rescue => e
      raised = e.class
    end
    assert_equal IOError, raised
    assert_equal [], StackchanCamera.calls
    assert_equal [], lamps
  end

  def test_a_camera_without_memory_goes_back_into_reset
    StackchanCamera.refuse
    assert_equal false, @remote.camera_start
    assert_equal [0x58, [0x03, 0b10000010]], @i2c.writes.last
    assert_equal [], lamps
  end

  def test_remote_camera_reports_the_state
    assert_equal ["<camera:off,error:none>\n"], @remote.camera
  end

  def test_a_robot_without_the_camera_answers_unknown
    robot = StackChan.robot { |bot| bot.face(:neutral); bot.face(:closed, eyes: :closed, mouth: :none) }
    remote = robot.wire(display: @display, led: @led, stdout: nil).remote
    assert_equal ["?\n"], remote.camera
    assert_equal false, remote.camera_start
    assert_equal false, remote.camera_shoot
    assert_equal(-1, remote.camera_size)
  end

  def camera(*handlers)
    badge = StackChan::Robot::Badge.new(display: @display, led: @led, x: 308, colour: 0xF800, lamp: 11, rgb: [40, 0, 0])
    StackChan::Robot::Camera.new(@i2c, badge: badge, dispatcher: @wiring.dispatcher, handlers: handlers)
  end

  def moves(before, after)
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = before
    seen = []
    watching = camera(->(r, x, amount) { seen << [r, x, amount] }, ->(_r, x, amount) { seen << [x, amount] })
    watching.start
    watching.tick(1000)
    StackchanCamera.thumbnail = after
    watching.tick(1200)
    seen
  end

  def lit(cells, brightness = 0xC0)
    picture = STILL.dup
    cells.each { |x, y| picture.setbyte(y * 40 + x, brightness) }
    picture
  end

  def test_the_dot_is_red_in_the_upper_right_corner
    @remote.camera_start
    assert_equal [[:draw_ellipse, [308, 11, 5, 5, 0xF800, { fill: true }]]], @display.calls
  end

  def test_the_reset_is_held_for_10_ms
    Machine.delays.clear
    @remote.camera_start
    assert_equal [10], Machine.delays
  end

  def test_every_motion_handler_hears_where_and_how_much_moved
    assert_equal [[@wiring.handle, -75, 64], [-75, 64]], moves(STILL, picture_with_a_square(2))
  end

  def test_motion_at_the_left_edge_is_minus_100
    assert_equal [-100, 24], moves(STILL, lit((0...24).map { |y| [0, y] }))[1]
  end

  def test_twenty_cells_are_motion_and_nineteen_are_not
    assert_equal [-55, 20], moves(STILL, lit((0...20).map { |x| [x, 3] }))[1]
    assert_equal [], moves(STILL, lit((0...19).map { |x| [x, 3] }))
  end

  def test_a_cell_moves_when_it_differs_by_more_than_24
    square = (0...64).map { |i| [i % 8, i / 8] }
    assert_equal [], moves(STILL, lit(square, 0x40 + 25))
    assert_equal 64, moves(STILL, lit(square, 0x40 + 26))[1][1]
  end

  def test_a_picture_that_is_not_there_yet_is_no_motion
    assert_equal [], moves(nil, STILL)
    assert_equal [], moves(STILL, nil)
  end

  def test_a_camera_nobody_started_stays_off
    StackchanCamera.state = :on
    resting = camera
    assert_nil resting.tick(1000)
    assert_equal [], StackchanCamera.calls
  end

  def test_the_pictures_start_again_exactly_800_ms_after_the_head_moved
    seen = []
    watching = camera(->(_r, x, _amount) { seen << x })
    watching.start
    StackchanCamera.state = :on
    StackchanCamera.thumbnail = STILL
    @wiring.handle.head(yaw_left: 30)
    watching.tick(1000)
    watching.tick(1800)
    StackchanCamera.thumbnail = picture_with_a_square(2)
    watching.tick(2000)
    assert_equal [-75], seen
  end

  def test_a_second_is_the_shortest_run_and_ends_on_time
    assert_equal true, @remote.camera_start(1)
    StackchanCamera.state = :on
    ticks(1000)
    assert_equal [], camera_calls(:stop)
    tick
    assert_equal [[:stop]], camera_calls(:stop)
  end

  def test_the_photo_is_taken_when_the_second_is_over
    @remote.camera_shoot
    StackchanCamera.state = :on
    ticks(1000)
    assert_equal [], camera_calls(:shoot)
    tick
    assert_equal [[:shoot, 60]], camera_calls(:shoot)
  end

  def test_the_exposure_waits_for_the_sensor
    @remote.camera_shoot
    ticks(2000)
    assert_equal [], camera_calls(:shoot)
    StackchanCamera.state = :on
    ticks(1000)
    assert_equal [], camera_calls(:shoot)
    tick
    assert_equal [[:shoot, 60]], camera_calls(:shoot)
  end

  def test_stop_says_that_it_stopped
    @remote.camera_start
    assert_equal true, @remote.camera_stop
  end

  def test_a_photo_from_a_camera_that_does_not_start_is_false
    StackchanCamera.refuse
    assert_equal false, @remote.camera_shoot
  end

  def test_the_smallest_photo_has_one_byte
    StackchanCamera.develops("j")
    @remote.camera_shoot
    StackchanCamera.state = :on
    ticks(1050)
    assert_equal 1, @remote.camera_size
  end

  def test_there_is_no_photo_while_the_camera_is_off_stopping_or_failed
    StackchanCamera.develops("j" * 100)
    assert_equal(-1, @remote.camera_size)
    @remote.camera_shoot
    StackchanCamera.state = :on
    ticks(1050)
    assert_equal 100, @remote.camera_size
    StackchanCamera.state = :failed
    assert_equal(-1, @remote.camera_size)
    StackchanCamera.state = :on
    @remote.camera_stop
    StackchanCamera.state = :shooting
    assert_equal(-1, @remote.camera_size)
  end

  def test_a_robot_without_the_camera_has_nothing_to_stop
    robot = StackChan.robot { |bot| bot.face(:neutral); bot.face(:closed, eyes: :closed, mouth: :none) }
    assert_equal false, robot.wire(display: @display, led: @led, stdout: nil).remote.camera_stop
  end
end
