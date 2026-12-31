class CameraTest < Picotest::Test
  STILL = "\x40" * 1200

  class FailingI2C
    def write(addr, *data)
      raise IOError, "I2C write failed"
    end
  end

  def setup
    StackchanCamera.reset
    StackchanLive.reset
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

  def test_live_starts_the_camera_at_100_ms_and_answers_where_to_connect
    assert_equal 0xD1, @remote.live_start(60, 35)
    assert_equal [[:start, 100]], camera_calls(:start)
    assert_equal [[:start, 35]], StackchanLive.calls
    assert_equal ["<live:off,links:0>\n"], @remote.live
    StackchanCamera.state = :on
    ticks(59_900)
    assert_equal 1, StackchanLive.calls.size
    ticks(200)
    assert_equal [:stop], StackchanLive.calls.last
    assert_equal 1, camera_calls(:stop).size
  end

  def test_live_ends_with_the_camera_whoever_stops_it
    [:live_stop, :camera_stop, :central_gone].each do |ends|
      setup
      @remote.live_start
      @remote.send(ends)
      assert_equal [[:start, 40], [:stop]], StackchanLive.calls
      assert_equal 1, camera_calls(:stop).size
    end
  end

  def test_a_central_that_goes_leaves_a_camera_that_was_not_live_alone
    @remote.camera_start
    @remote.central_gone
    assert_equal [], camera_calls(:stop)
    assert_equal [], StackchanLive.calls
  end

  def subtitles = @display.calls.select { |name, _| name == :draw_text }.map { |_, args| args[2] }

  def test_the_number_to_enter_is_on_the_screen_until_it_is_answered_and_nowhere_else
    @remote.live_start
    ticks(200)
    assert_equal [], subtitles
    StackchanLive.number = 1234
    ticks(100)
    assert_equal ["PIN 001234"], subtitles
    ticks(1100)
    assert_equal ["PIN 001234"] * 2, subtitles
    assert_equal false, @remote.live.join.include?("1234")
    StackchanLive.number = nil
    ticks(2000)
    assert_equal ["PIN 001234", "PIN 001234", ""], subtitles
  end

  def test_the_number_leaves_the_screen_when_the_camera_is_stopped
    @remote.live_start
    StackchanLive.number = 999_999
    ticks(100)
    @remote.live_stop
    StackchanLive.number = nil
    StackchanCamera.state = :off
    ticks(100)
    assert_equal ["PIN 999999", ""], subtitles
  end

  def test_live_that_cannot_start_leaves_the_camera_off
    [0, 101, "40"].each { |quality| assert_equal false, @remote.live_start(30, quality) }
    assert_equal false, @remote.live_start(0)
    assert_equal [], StackchanCamera.calls
    StackchanLive.refuse
    assert_equal false, @remote.live_start
    assert_equal 1, camera_calls(:stop).size
    assert_equal 1, StackchanLive.calls.size
  end

  def test_remote_camera_reports_the_state
    assert_equal ["<camera:off,error:none>\n"], @remote.camera
  end

  def test_a_robot_without_the_camera_answers_unknown
    robot = StackChan.robot { |bot| bot.face(:neutral); bot.face(:closed, eyes: :closed, mouth: :none) }
    remote = robot.wire(display: @display, led: @led, stdout: nil).remote
    assert_equal ["?\n"], remote.camera
    assert_equal ["?\n"], remote.live
    assert_equal false, remote.live_start
    assert_equal false, remote.live_stop
    assert_equal false, remote.camera_start
    assert_equal false, remote.camera_shoot
    assert_equal(-1, remote.camera_size)
  end
end
