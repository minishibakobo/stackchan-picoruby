class EarTest < Picotest::Test
  class Chip
    attr_reader :calls
    attr_accessor :broken

    def initialize
      @calls = []
      @broken = false
    end

    def start
      raise IOError, "I2C write failed" if @broken
      @calls << :start
    end

    def stop
      raise IOError, "I2C write failed" if @broken
      @calls << :stop
    end
  end

  def setup
    StackchanEar.reset
    StackchanLive.reset
    @chip    = Chip.new
    @display = FakeDisplay.new
    @led     = FakeLed.new
    @now     = 0
    @wiring  = wire { |_bot| nil }
    @remote  = @wiring.remote
  end

  def wire(&more)
    robot = StackChan.robot do |bot|
      bot.face :neutral
      bot.face :closed, eyes: :closed, mouth: :none
      more.call(bot)
    end
    robot.wire(display: @display, led: @led, mic: @chip, stdout: nil)
  end

  def ticks(ms)
    left = ms / 50
    while left > 0
      @now += 50
      @wiring.ticker.tick(@now)
      left -= 1
    end
  end

  def lamps
    @led.calls.select { |c| c[0] == :lamp }.map { |c| c[1] }
  end

  def test_the_microphone_is_off_until_someone_asks
    ticks(1000)
    assert_equal [], @chip.calls
    assert_false StackchanEar.listening?
    assert_equal [], lamps
  end

  def test_open_starts_the_chip_and_shows_that_the_robot_listens
    assert_equal true, @remote.hear_open
    assert_equal [:start], @chip.calls
    assert_true StackchanEar.listening?
    assert_equal [[0, [0, 0, 40]]], lamps
    assert_equal 1, @display.calls.select { |c| c[0] == :draw_ellipse && c[1][4] == 0x001F }.size
  end

  def test_opening_twice_starts_the_chip_once
    @remote.hear_open
    assert_equal true, @remote.hear_open
    assert_equal [:start], @chip.calls
  end

  def test_stop_silences_the_chip_and_takes_the_sign_away
    @remote.hear_open
    assert_equal true, @remote.hear_stop
    assert_equal [:start, :stop], @chip.calls
    assert_false StackchanEar.listening?
    assert_equal [0, nil], lamps.last
    assert_equal false, @remote.hear_stop
  end

  def test_what_is_heard_is_handed_over_once_in_whole_blocks
    @remote.hear_open
    StackchanEar.hears("a" * 1980 + "b" * 132)
    assert_equal "a" * 1980, @remote.hear_read
    assert_equal "b" * 132, @remote.hear_read
    assert_equal "", @remote.hear_read
    StackchanEar.hears("c" * 3000)
    assert_equal [1980, 132], [4000, 132].map { |room| @remote.hear_read(room).bytesize }
  end

  def test_an_ear_nobody_reads_for_a_minute_stops
    @remote.hear_open
    ticks(50_000)
    @remote.hear_read
    ticks(59_900)
    assert_true StackchanEar.listening?
    ticks(200)
    assert_false StackchanEar.listening?
    assert_equal [:start, :stop], @chip.calls
  end

  def test_an_ear_opened_again_after_it_was_forgotten_has_its_minute_back
    @remote.hear_open
    ticks(60_100)
    assert_false StackchanEar.listening?
    @remote.hear_open
    ticks(50_000)
    assert_true StackchanEar.listening?
  end

  def test_reading_the_tape_keeps_the_ear_open_too
    @remote.hear_open
    ticks(50_000)
    @remote.hear_tape(0)
    ticks(50_000)
    assert_true StackchanEar.listening?
  end

  def test_the_ear_stops_when_the_central_goes
    @remote.hear_open
    @remote.central_gone
    assert_false StackchanEar.listening?
    assert_false @remote.exposed.include?(:central_gone)
  end

  def test_a_chip_that_does_not_answer_leaves_the_ear_shut
    @chip.broken = true
    raised = nil
    begin
      @remote.hear_open
    rescue => e
      raised = e.class
    end
    assert_equal IOError, raised
    assert_false StackchanEar.listening?
    assert_equal [], lamps
  end

  def failure
    yield
    nil
  rescue => e
    e.class
  end

  def test_an_ear_whose_lamp_did_not_answer_can_still_be_stopped
    @led.broken = true
    assert_equal IOError, failure { @remote.hear_open }
    @led.broken = false
    assert_equal true, @remote.hear_stop
    assert_false StackchanEar.listening?
    assert_equal [:start, :stop], @chip.calls
  end

  def test_a_lamp_that_does_not_answer_does_not_keep_the_chip_on
    @remote.hear_open
    @led.broken = true
    @remote.central_gone
    assert_equal [:start, :stop], @chip.calls
    assert_false StackchanEar.listening?
  end

  def test_a_chip_that_does_not_answer_when_the_central_goes_leaves_no_sign
    @remote.hear_open
    @chip.broken = true
    @remote.central_gone
    assert_equal [0, nil], lamps.last
    assert_false StackchanEar.listening?
  end

  def test_an_ear_without_memory_stops_the_chip_again
    StackchanEar.refuse
    assert_equal false, @remote.hear_open
    assert_equal [:start, :stop], @chip.calls
    assert_equal [], lamps
  end

  def test_the_settings_of_the_app_are_there_before_the_first_sound
    @wiring = wire { |bot| bot.hear aec: 1, delay: 40 }
    @wiring.remote.hear_open
    assert_equal({ "aec" => 1, "delay" => 40 }, StackchanEar.settings)
  end

  def test_settings_can_be_changed_from_outside
    assert_equal true, @remote.hear_set("barge", 1)
    assert_equal true, @remote.hear_set("leak", "80")
    assert_equal false, @remote.hear_set("nothing", 1)
    assert_equal({ "barge" => 1, "leak" => 80 }, StackchanEar.settings)
  end

  def test_an_unknown_setting_in_the_app_raises
    assert_raise(ArgumentError) { wire { |bot| bot.hear loud: 1 } }
    assert_raise(ArgumentError) { wire { |bot| bot.hear aec: "on" } }
  end

  def test_the_tape_and_the_probe_are_reached
    @remote.hear_open
    assert_equal true, @remote.hear_probe
    assert_equal true, @remote.hear_record(16_000)
    assert_equal [16_000], StackchanEar.recorded
    StackchanEar.tape = "t" * 3000
    assert_equal ["t" * 1980, "t" * 1020], [@remote.hear_tape(0), @remote.hear_tape(1980)]
    assert_equal ["<hear:on,aec:0>\n"], @remote.hear
  end

  def test_a_viewer_who_wants_sound_opens_the_microphone_and_its_end_shuts_it
    ticks(100)
    assert_equal [], @chip.calls
    StackchanLive.wants_sound = true
    ticks(70_000)
    assert_equal [:start], @chip.calls
    assert_true StackchanEar.for_live?
    assert_equal [0, [0, 0, 40]], lamps.last
    StackchanLive.wants_sound = false
    ticks(50)
    assert_equal [:start, :stop], @chip.calls
    assert_false StackchanEar.listening?
    assert_equal [0, nil], lamps.last
  end

  def test_while_a_viewer_listens_a_conversation_is_told_no
    StackchanLive.wants_sound = true
    ticks(50)
    StackchanEar.hears("a" * 132)
    StackchanEar.tape = "t"
    assert_equal [false, false, false, false], [@remote.hear_open, @remote.hear_stop, @remote.hear_probe, @remote.hear_record(1)]
    assert_equal ["", ""], [@remote.hear_read, @remote.hear_tape(0)]
    assert_true StackchanEar.listening?
    StackchanLive.wants_sound = false
    ticks(50)
    assert_equal true, @remote.hear_open
    assert_false StackchanEar.for_live?
  end

  def test_while_a_conversation_listens_the_viewer_is_told_no_and_the_conversation_goes_on
    @remote.hear_open
    StackchanLive.wants_sound = true
    ticks(200)
    assert_equal [StackchanLive::IN_USE], StackchanLive.refusals
    assert_equal [:start], @chip.calls
    StackchanEar.hears("a" * 132)
    assert_equal "a" * 132, @remote.hear_read
  end

  def test_a_microphone_that_does_not_start_is_told_to_the_viewer_once
    @chip.broken = true
    StackchanLive.wants_sound = true
    ticks(200)
    assert_equal [StackchanLive::BROKEN], StackchanLive.refusals
    assert_false StackchanEar.listening?
    @chip.broken = false
    StackchanEar.refuse
    StackchanLive.wants_sound = true
    ticks(200)
    assert_equal 2, StackchanLive.refusals.size
    assert_equal [:start, :stop], @chip.calls
  end

  def test_the_central_that_goes_takes_the_viewers_microphone_too
    StackchanLive.wants_sound = true
    ticks(50)
    @remote.central_gone
    assert_equal [:start, :stop], @chip.calls
    assert_false StackchanEar.listening?
  end

  def test_a_robot_without_a_microphone_answers_so
    robot = StackChan.robot { |bot| bot.face(:neutral); bot.face(:closed, eyes: :closed, mouth: :none) }
    remote = robot.wire(display: @display, led: @led, stdout: nil).remote
    assert_equal false, remote.hear_open
    assert_equal "", remote.hear_read
    assert_equal [false, false, false], [remote.hear_set("barge", 1), remote.hear_probe, remote.hear_record(1)]
    assert_equal ["?\n"], remote.hear
    remote.central_gone
  end
end
