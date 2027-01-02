class LinkLoopTest < Picotest::Test
  class FakePort
    attr_reader :pops, :event_popped_count, :releases

    def initialize
      @events = []
      @pops = []
      @event_popped_count = 0
      @releases = 0
    end

    def queue_event(ev)
      @events << ev
    end

    def pop_event(timeout_ms:)
      @pops << timeout_ms
      @events.shift
    end

    def event_popped
      @event_popped_count += 1
    end

    def disconnect_central
      @releases += 1
    end
  end

  class NullDrb
    attr_accessor :active
    attr_reader :disconnects

    def initialize
      @active = false
      @disconnects = 0
    end

    def service(_port)
      was = @active
      @active = false
      was
    end

    def disconnected
      @disconnects += 1
    end
  end

  class NullRemote
    attr_reader :gone

    def sounding = false

    def central_gone
      @gone = true
    end
  end

  class SoundingRemote < NullRemote
    attr_accessor :sounding
  end

  class FakeTicker
    attr_reader :ticks

    def initialize
      @ticks = []
    end

    def tick(now_ms)
      @ticks << now_ms
    end
  end

  def setup
    @port    = FakePort.new
    @ticker  = FakeTicker.new
    @packets = []
    @now     = 5_000
    @drb     = NullDrb.new
    @link    = link_with(release_after: nil)
  end

  def link_with(release_after:, drb: @drb, remote: NullRemote.new)
    StackChan::Robot::LinkLoop.new(
      port: @port, ticker: @ticker,
      on_packet: ->(pkt) { @packets << pkt },
      clock: -> { @now },
      drb: drb,
      remote: remote,
      release_after: release_after,
    )
  end

  def drb_tick(link)
    @drb.active = true
    link.tick
  end

  def test_tick_pops_with_tick_ms_and_calls_event_popped_without_an_event
    @link.tick
    assert_equal [StackChan::Robot::LinkLoop::TICK_MS], @port.pops
    assert_equal 1, @port.event_popped_count
  end

  def test_tick_dispatches_string_events_only
    @port.queue_event("\x60\x00\x02")
    @link.tick
    @port.queue_event(:heartbeat)
    @link.tick
    assert_equal ["\x60\x00\x02"], @packets
  end

  DISCONNECTED = "\x05\x04\x00\x01\x00\x13"

  def hear(*events)
    events.each do |event|
      @port.queue_event(event)
      @link.tick
    end
  end

  def test_an_end_of_the_link_told_twice_in_a_row_is_handled_once
    hear(DISCONNECTED, DISCONNECTED)
    assert_equal [DISCONNECTED], @packets
  end

  def test_a_heartbeat_between_the_two_does_not_make_them_two_ends
    hear(DISCONNECTED, :heartbeat, DISCONNECTED)
    assert_equal [DISCONNECTED], @packets
  end

  def test_the_end_of_the_next_link_is_handled_too
    arrived = "\xB5\x04\x01\x00\x00\x02"
    hear(DISCONNECTED, DISCONNECTED, arrived, DISCONNECTED, DISCONNECTED)
    assert_equal [DISCONNECTED, arrived, DISCONNECTED], @packets
  end

  def test_the_end_of_the_next_link_is_handled_when_each_is_told_once
    arrived = "\xB5\x04\x01\x00\x00\x02"
    hear(DISCONNECTED, arrived, DISCONNECTED)
    assert_equal [DISCONNECTED, arrived, DISCONNECTED], @packets
  end

  def test_ticker_runs_every_tick_with_the_clock
    @link.tick
    @now += 20
    @link.tick
    assert_equal [5000, 5020], @ticker.ticks
  end

  def test_tick_ms_is_20
    assert_equal 20, StackChan::Robot::LinkLoop::TICK_MS
  end

  def test_the_release_fires_once_release_after_ms_after_the_last_drb_traffic
    link = link_with(release_after: 1000)
    drb_tick(link)
    @now += 999
    link.tick
    assert_equal 0, @port.releases
    @now += 1
    link.tick
    assert_equal 1, @port.releases
    @now += 5_000
    link.tick
    link.tick
    assert_equal 1, @port.releases
  end

  def test_drb_traffic_restarts_the_release_timer
    link = link_with(release_after: 1000)
    drb_tick(link)
    @now += 800
    drb_tick(link)
    @now += 800
    link.tick
    assert_equal 0, @port.releases
    @now += 200
    link.tick
    assert_equal 1, @port.releases
  end

  def test_no_release_while_no_central_is_connected
    link = link_with(release_after: 1000)
    link.tick
    @now += 10_000
    link.tick
    assert_equal 0, @port.releases
    drb_tick(link)
    @now += 1_000
    link.tick
    link.disconnected
    @now += 10_000
    link.tick
    assert_equal 1, @port.releases
  end

  def test_the_remote_hears_that_the_central_is_gone
    remote = NullRemote.new
    link = link_with(release_after: nil, remote: remote)
    link.tick
    assert_nil remote.gone
    link.disconnected
    assert_equal true, remote.gone
  end

  def test_the_next_central_is_released_again
    link = link_with(release_after: 1000)
    drb_tick(link)
    @now += 1_000
    link.tick
    link.disconnected
    drb_tick(link)
    @now += 1_000
    link.tick
    assert_equal 2, @port.releases
  end

  def test_a_dropped_central_is_not_released_after_the_disconnect
    link = link_with(release_after: 1000)
    drb_tick(link)
    link.disconnected
    @now += 1_000
    link.tick
    assert_equal 0, @port.releases
  end

  def test_a_central_that_arrives_and_stays_silent_is_released_release_after_ms_after_it_arrived
    link = link_with(release_after: 1000)
    link.central_arrived
    @now += 999
    link.tick
    assert_equal 0, @port.releases
    @now += 1
    link.tick
    assert_equal 1, @port.releases
  end

  def test_drb_traffic_after_the_arrival_restarts_the_release_timer
    link = link_with(release_after: 1000)
    link.central_arrived
    @now += 800
    drb_tick(link)
    @now += 800
    link.tick
    assert_equal 0, @port.releases
    @now += 200
    link.tick
    assert_equal 1, @port.releases
  end

  def test_an_arrival_does_nothing_without_release_after
    link = link_with(release_after: nil)
    link.central_arrived
    @now += 3_600_000
    link.tick
    assert_equal 0, @port.releases
  end

  def test_no_release_fires_after_disconnected_until_the_next_arrival
    link = link_with(release_after: 1000)
    link.central_arrived
    link.disconnected
    @now += 10_000
    link.tick
    assert_equal 0, @port.releases
    link.central_arrived
    @now += 1_000
    link.tick
    assert_equal 1, @port.releases
  end

  def test_without_release_after_the_link_is_never_released
    drb_tick(@link)
    @now += 3_600_000
    @link.tick
    assert_equal 0, @port.releases
  end

  def test_disconnected_resets_the_drb_channel
    @link.disconnected
    assert_equal 1, @drb.disconnects
  end

  def test_the_link_is_not_released_while_sound_is_playing
    remote = SoundingRemote.new
    remote.sounding = true
    link = link_with(release_after: 1000, remote: remote)
    drb_tick(link)
    5.times do
      @now += 999
      link.tick
    end
    assert_equal 0, @port.releases
    remote.sounding = false
    link.tick
    @now += 1_000
    link.tick
    assert_equal 1, @port.releases
  end
end
