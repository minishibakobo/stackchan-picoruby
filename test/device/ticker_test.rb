class TickerTest < Picotest::Test
  class FakeTouch
    attr_accessor :next_zone, :raise_next
    attr_reader :polls

    def initialize
      @polls = 0
      @next_zone = nil
      @raise_next = false
    end

    def poll
      @polls += 1
      if @raise_next
        @raise_next = false
        raise "i2c fail"
      end
      z = @next_zone
      @next_zone = nil
      z
    end
  end

  class FakeFace
    LOG = []

    def redraw_eyes_closed(_display)
      LOG << :closed
    end

    def redraw_eyes_open(_display)
      LOG << :open
    end
  end


  def setup
    @display    = FakeDisplay.new
    @led        = FakeLed.new
    @touch      = FakeTouch.new
    @dispatcher = RobotTables.dispatcher(display: @display, led: @led, stdout: nil)
    @remote     = StackChan::Robot::Remote.new(@dispatcher)
    FakeFace::LOG.clear
    @ticker = ticker
  end

  class FakePanel
    attr_accessor :next_tap, :raise_next
    attr_reader :polls

    def initialize
      @polls = 0
      @next_tap = nil
      @raise_next = false
    end

    def poll
      @polls += 1
      if @raise_next
        @raise_next = false
        raise IOError, "I2C read failed"
      end
      tap = @next_tap
      @next_tap = nil
      tap
    end
  end

  def ticker(touch: @touch, dispatcher: @dispatcher, touch_handlers: RobotTables.touch_handlers, periodic: [], remote: @remote, screen: nil)
    StackChan::Robot::Ticker.new(
      display: @display, led: @led, touch: touch, dispatcher: dispatcher,
      remote: remote, screen: screen,
      touch_handlers: touch_handlers, periodic: periodic
    )
  end

  def screen(panel, handlers = [], clock: -> { 0 })
    StackChan::Robot::Screen.new(panel, handlers, clock: clock)
  end

  def test_the_screen_is_read_with_the_head_once_every_50ms
    panel = FakePanel.new
    t = ticker(screen: screen(panel))
    t.tick(1000)
    t.tick(1049)
    assert_equal 1, panel.polls
    t.tick(1050)
    assert_equal 2, panel.polls
    assert_equal 2, @touch.polls
  end

  def test_a_tap_runs_the_first_handler_whose_area_holds_it
    panel = FakePanel.new
    got = []
    t = ticker(screen: screen(panel, [[10..20, 30..40, ->(_r, x, y) { got << [:small, x, y] }],
                                      [nil, nil, ->(_r, x, y) { got << [:whole, x, y] }]]))
    panel.next_tap = [20, 30]
    t.tick(0)
    panel.next_tap = [21, 30]
    t.tick(50)
    panel.next_tap = [20, 41]
    t.tick(100)
    assert_equal [[:small, 20, 30], [:whole, 21, 30], [:whole, 20, 41]], got
  end

  def test_a_tap_handler_receives_the_handle
    panel = FakePanel.new
    got = []
    t = ticker(screen: screen(panel, [[nil, nil, ->(r, _x, _y) { got << r }]]))
    panel.next_tap = [1, 2]
    t.tick(0)
    assert_equal [@dispatcher.robot_handle], got
  end

  def test_touches_keep_the_order_of_the_head_and_the_screen
    panel = FakePanel.new
    t = ticker(screen: screen(panel))
    @touch.next_zone = 0
    panel.next_tap = [10, 20]
    t.tick(0)
    @touch.next_zone = 2
    t.tick(50)
    assert_equal [0, [10, 20], 2], @remote.touches
  end

  def test_a_touch_nobody_fetches_is_forgotten_after_three_seconds
    panel = FakePanel.new
    t = ticker(screen: screen(panel))
    panel.next_tap = [10, 20]
    t.tick(0)
    @touch.next_zone = 1
    t.tick(1000)
    t.tick(2950)
    assert_equal [[10, 20], 1], @remote.touches
    panel.next_tap = [10, 20]
    t.tick(4000)
    @touch.next_zone = 1
    t.tick(5000)
    t.tick(7000)
    assert_equal [1], @remote.touches
    t.tick(20_000)
    assert_equal [], @remote.touches
  end

  def test_a_failing_screen_leaves_the_head_working_and_is_counted
    panel = FakePanel.new
    s = screen(panel)
    t = ticker(screen: s)
    panel.raise_next = true
    @touch.next_zone = 1
    t.tick(0)
    assert_equal [1], @remote.touches
    assert_true s.report.start_with?("reads:1,fails:1,taps:0")
  end

  def test_a_failing_head_leaves_the_screen_working
    panel = FakePanel.new
    t = ticker(screen: screen(panel))
    @touch.raise_next = true
    panel.next_tap = [5, 6]
    t.tick(0)
    assert_equal [[5, 6]], @remote.touches
  end

  def test_a_tap_reaches_the_controller_even_when_its_handler_raises
    panel = FakePanel.new
    t = ticker(screen: screen(panel, [[0..5, nil, ->(_r, _x, _y) { raise IOError, "led" }]]))
    panel.next_tap = [5, 6]
    t.tick(0)
    panel.next_tap = [6, 6]
    t.tick(50)
    assert_equal [[5, 6], [6, 6]], @remote.touches
  end

  def test_the_screen_reports_what_it_read_and_the_slowest_read
    panel = FakePanel.new
    times = [100, 940, 2000, 5100]
    s = screen(panel, clock: -> { times.shift })
    panel.next_tap = [7, 8]
    s.poll
    s.poll
    assert_equal "reads:2,fails:0,taps:1,x:7,y:8,slowest_us:3100", s.report
  end

  def test_the_pace_of_the_vm_is_kept_until_it_is_asked_for
    t = ticker
    [1000, 1040, 1140, 1390].each { |now| t.tick(now) }
    assert_equal ["<pace:rounds:4,slowest_ms:250,over_100_ms:1>\n"], @remote.pace
    t.tick(1400)
    assert_equal ["<pace:rounds:1,slowest_ms:10,over_100_ms:0>\n"], @remote.pace
  end

  def test_a_tap_is_answered_while_a_sound_plays
    StackchanStream.reset
    speaker = Object.new
    voice = StackChan::Robot::Voice.new
    remote = StackChan::Robot::Remote.new(@dispatcher, speaker: speaker, voice: voice)
    panel = FakePanel.new
    got = []
    t = ticker(remote: remote, screen: screen(panel, [[nil, nil, ->(_r, x, y) { got << [x, y] }]]))
    remote.stream_open
    StackchanStream.level = 60
    panel.next_tap = [3, 4]
    t.tick(1000)
    assert_equal [[3, 4]], got
  end

  def test_the_led_animation_waits_while_a_sound_moves_the_lights
    StackchanStream.reset
    speaker = Object.new
    voice = StackChan::Robot::Voice.new
    remote = StackChan::Robot::Remote.new(@dispatcher, speaker: speaker, voice: voice)
    t = ticker(remote: remote)
    remote.stream_open
    StackchanStream.level = 60
    t.tick(1000)
    assert_equal [], led_ticks
    assert_equal 1, @led.calls.select { |c| c.first == :glow }.size
    remote.stream_finish
    t.tick(1100)
    assert_equal [1100], led_ticks
  end

  def led_ticks
    @led.calls.select { |c| c.first == :tick }.map { |c| c.last.first }
  end

  def flashes
    @led.calls.select { |c| c.first == :flash_side }.map(&:last)
  end

  def blinking_dispatcher
    face = FakeFace.new
    StackChan::Robot::Dispatcher.new(
      display: @display, led: @led, stdout: nil,
      faces: { neutral: face, closed: face }, face_index: {}
    )
  end

  def test_touch_polls_on_the_first_tick_then_every_50ms
    @ticker.tick(1000)
    @ticker.tick(1049)
    assert_equal 1, @touch.polls
    @ticker.tick(1050)
    assert_equal 2, @touch.polls
  end

  def test_touch_zone_0_draws_surprised_and_flashes_both_green
    @touch.next_zone = 0
    @ticker.tick(1000)
    assert_equal :open, @dispatcher.current_face.mouth
    assert_equal [[:both, 0, 60, 0, 300]], flashes
    assert_equal [0], @remote.touches
  end

  def test_touch_zone_1_draws_angry_and_flashes_right_red
    @touch.next_zone = 1
    @ticker.tick(1000)
    assert_equal :angry, @dispatcher.current_face.brows
    assert_equal [[:right, 60, 0, 0, 300]], flashes
  end

  def test_touch_zone_2_draws_sad_and_flashes_left_blue
    @touch.next_zone = 2
    @ticker.tick(1000)
    assert_equal(-8, @dispatcher.current_face.mouth)
    assert_equal [[:left, 0, 0, 60, 300]], flashes
    assert_equal [2], @remote.touches
  end

  def test_touch_redraws_the_face_on_the_display
    @touch.next_zone = 1
    @ticker.tick(1000)
    assert_equal 4, @display.calls.select { |c| c.first == :draw_line }.size
  end

  def test_a_zone_without_a_handler_still_notifies_and_draws_nothing
    t = ticker(touch_handlers: {})
    @touch.next_zone = 1
    t.tick(1000)
    assert_equal [1], @remote.touches
    assert_equal [], @display.calls
    assert_equal [], flashes
  end

  def test_a_touch_handler_receives_the_handle
    got = []
    t = ticker(touch_handlers: { 1 => ->(r) { got << r } })
    @touch.next_zone = 1
    t.tick(1000)
    assert_equal [@dispatcher.robot_handle], got
  end

  def test_no_touch_sensor_is_skipped
    t = ticker(touch: nil)
    t.tick(1000)
    assert_equal [], @remote.touches
  end

  def test_touch_poll_error_is_swallowed
    @touch.raise_next = true
    @ticker.tick(1000)
    @touch.next_zone = 0
    @ticker.tick(1050)
    assert_equal [0], @remote.touches
  end

  def test_a_touch_reaches_the_controller_even_when_its_handler_raises
    t = ticker(touch_handlers: { 0 => ->(_r) { raise IOError, "led" } })
    @touch.next_zone = 0
    t.tick(1000)
    assert_equal [0], @remote.touches
  end

  def test_led_ticks_every_50ms_with_the_current_time
    @ticker.tick(1000)
    @ticker.tick(1020)
    @ticker.tick(1050)
    assert_equal [1000, 1050], led_ticks
  end

  def test_a_periodic_handler_fires_one_period_after_the_first_tick_then_every_period
    fired = []
    t = ticker(periodic: [[300, ->(r) { fired << r }]])
    t.tick(1000)
    t.tick(1299)
    assert_equal [], fired
    t.tick(1300)
    assert_equal 1, fired.size
    t.tick(1599)
    assert_equal 1, fired.size
    t.tick(1600)
    assert_equal [@dispatcher.robot_handle, @dispatcher.robot_handle], fired
  end

  def test_periodic_handlers_keep_their_own_periods
    fired = []
    t = ticker(periodic: [[100, ->(_r) { fired << :a }], [250, ->(_r) { fired << :b }]])
    t.tick(0)
    t.tick(100)
    t.tick(200)
    t.tick(250)
    t.tick(300)
    assert_equal [:a, :a, :b, :a], fired
  end

  def test_a_raising_periodic_handler_is_logged_and_the_next_period_still_fires
    fired = []
    calls = 0
    t = ticker(periodic: [[100, ->(_r) { calls += 1; raise IOError, "led" if calls == 1; fired << calls }]])
    t.tick(0)
    t.tick(100)
    t.tick(200)
    assert_equal [2], fired
  end

  def test_a_raising_periodic_handler_does_not_starve_the_ones_after_it
    fired = []
    t = ticker(periodic: [[100, ->(_r) { raise IOError, "led" }], [100, ->(_r) { fired << :b }]])
    t.tick(0)
    t.tick(100)
    assert_equal [:b], fired
  end

  def test_a_periodic_handler_reaches_the_led
    t = ticker(periodic: [[500, ->(r) { r.led(:both, [1, 2, 3], mode: :breathing) }]])
    t.tick(0)
    t.tick(500)
    assert_equal [[:animate_side, [:both, 1, 2, 3, :breathing]]], @led.calls.select { |c| c.first == :animate_side }
  end

  def test_blink_closes_after_5s_and_opens_150ms_later_without_delay_ms
    t = ticker(dispatcher: blinking_dispatcher, periodic: [[5000, ->(r) { r.blink(150) }]])
    before = Machine.uptime_us
    t.tick(1000)
    t.tick(5999)
    assert_equal [], FakeFace::LOG
    t.tick(6000)
    assert_equal [:closed], FakeFace::LOG
    t.tick(6100)
    assert_equal [:closed], FakeFace::LOG
    t.tick(6150)
    assert_equal [:closed, :open], FakeFace::LOG
    assert_equal before, Machine.uptime_us
  end

  def test_blink_repeats_5s_after_the_previous_close
    t = ticker(dispatcher: blinking_dispatcher, periodic: [[5000, ->(r) { r.blink(150) }]])
    t.tick(0)
    t.tick(5000)
    t.tick(5150)
    t.tick(9999)
    assert_equal [:closed, :open], FakeFace::LOG
    t.tick(10000)
    assert_equal [:closed, :open, :closed], FakeFace::LOG
  end

  def test_without_a_periodic_blink_the_eyes_never_close
    t = ticker(dispatcher: blinking_dispatcher)
    t.tick(0)
    t.tick(5000)
    t.tick(10000)
    assert_equal [], FakeFace::LOG
  end

  def test_blink_reopens_on_the_real_face_with_its_eyes
    t = ticker(periodic: [[5000, ->(r) { r.blink(150) }]])
    t.tick(0)
    @dispatcher.show_face(:neutral)
    @display.calls.clear
    t.tick(5000)
    assert_equal [:draw_rect, :draw_rect, :draw_line, :draw_line], @display.calls.map(&:first)
    @display.calls.clear
    t.tick(5150)
    assert_equal [:draw_rect, :draw_rect, :draw_ellipse, :draw_ellipse], @display.calls.map(&:first)
  end

  class BrokenSense
    def tick(_now)
      raise IOError, "camera"
    end
  end

  def said_by(ticker)
    said = []
    ticker.define_singleton_method(:puts) { |line| said << line }
    yield ticker
    said
  end

  def test_what_went_wrong_is_printed
    panel = FakePanel.new
    panel.next_tap = [1, 2]
    @touch.raise_next = true
    broken = StackChan::Robot::Ticker.new(
      display: @display, led: @led, touch: @touch, dispatcher: @dispatcher, remote: @remote, camera: BrokenSense.new,
      screen: screen(panel, [[nil, nil, ->(_r, _x, _y) { raise IOError, "tap" }]]),
      periodic: [[100, ->(_r) { raise IOError, "every" }]]
    )
    said = said_by(broken) { |t| t.tick(0); @touch.raise_next = false; t.tick(100) }
    assert_equal ["[application] touch poll error: RuntimeError: i2c fail",
                  "[application] tap error: IOError: tap",
                  "[application] senses error: IOError: camera",
                  "[application] senses error: IOError: camera",
                  "[application] periodic error: IOError: every"], said
  end

  def test_a_robot_without_sensors_has_nothing_to_complain_about
    assert_equal [], said_by(ticker(touch: nil)) { |t| t.tick(0) }
  end

  def test_a_screen_nobody_touched_reports_no_place
    assert_equal "reads:0,fails:0,taps:0,x:-1,y:-1,slowest_us:0", screen(FakePanel.new).report
  end

  def test_a_tap_outside_every_area_has_no_handler
    assert_nil screen(FakePanel.new, [[0..5, 0..5, :corner]]).handler_for([6, 0])
  end
end
