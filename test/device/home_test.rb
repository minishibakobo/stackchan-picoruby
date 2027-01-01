class HomeTest < Picotest::Test
  class Panel
    attr_accessor :tap

    def poll
      tap = @tap
      @tap = nil
      tap
    end
  end

  class Chip
    attr_reader :calls

    def initialize
      @calls = []
    end

    def start = @calls << :start
    def stop = @calls << :stop
  end

  def setup
    StackchanHome.reset
    StackchanCall.reset
    StackchanVoice.reset
    StackchanStream.reset
    StackchanEar.reset
    Muse.reset
    HomeKit::Accessory.made = nil
    HomeKit::Accessory.broken = false
    @panel = Panel.new
    @chip = Chip.new
    @now = 0
    @seen = seen = []
    @robot = StackChan.robot do |bot|
      bot.hear aec: 1
      bot.face :neutral
      bot.face :joy, mouth: 18
      bot.face :closed, eyes: :closed, mouth: :none
      bot.on_tap { |_r, x, y| seen << [:tap, x, y] }
      bot.home_switch("lamp") { |r, on| seen << on; r.face(on ? :joy : :neutral) }
      bot.home_command("robot.say", "Speak.", { text: "string" }) { |r, given| r.say(given["text"]) }
      bot.home_command("robot.count", "Count.") { |_r, given| { "count" => given.size } }
    end
    @home = StackChan::Robot::Home.new(@robot, display: FakeDisplay.new, led: FakeLed.new, speaker: :speaker, screen: @panel, camera: :camera, mic: @chip)
  end

  def tap
    @panel.tap = [10, 20]
    @home.tick(@now += 60)
  end

  def test_homekit_waits_for_the_network_and_starts_once
    @home.tick(0)
    assert_nil HomeKit::Accessory.made
    StackchanHome.online = true
    @home.tick(20)
    accessory = HomeKit::Accessory.made
    @home.tick(40)
    assert_equal ["lamp"], accessory.switches.map { |switch| switch.name }
    assert_equal "123-45-670", accessory.setup_code
    assert_equal 1, HomeKit::Accessory.made.starts
  end

  def test_a_switch_of_the_home_app_reaches_its_handler_with_what_it_became
    StackchanHome.online = true
    @home.tick(0)
    HomeKit::Accessory.made.writes << [0, true] << [0, false]
    @home.tick(20)
    assert_equal [true, false], @seen
  end

  def test_the_robot_goes_on_when_homekit_does_not_start
    StackchanHome.online = true
    HomeKit::Accessory.broken = true
    @home.tick(0)
    Muse.asked << ["robot.count", { "a" => 1 }]
    @home.tick(20)
    assert_equal [{ "count" => 1 }], Muse.answers
    assert_equal 0, HomeKit::Accessory.made.starts
  end

  def test_muse_is_told_of_every_command_and_gets_a_hash_back
    assert_equal ["Speak.", { text: "string" }], Muse.commands["robot.say"][0, 2]
    Muse.asked << ["robot.say", { "text" => "やあ" }] << ["robot.count", nil]
    @home.tick(0)
    assert_equal ["やあ"], StackchanVoice.said
    assert_equal [{ "done" => true }, { "count" => 0 }], Muse.answers
  end

  def test_a_tap_on_the_screen_is_the_setup_button_and_still_a_tap
    @panel.tap = [10, 20]
    @home.tick(0)
    @home.tick(60)
    assert_equal 1, StackchanHome.presses
    assert_equal [[:tap, 10, 20]], @seen
  end

  def test_the_microphone_is_off_until_a_tap_calls_muse_and_off_again_after_the_next_tap
    StackchanCall.ready = true
    @home.tick(0)
    assert_equal [], @chip.calls
    tap
    assert_equal [[:start], true, 1], [@chip.calls, StackchanEar.listening?, StackchanCall.starts]
    assert_equal 0, StackchanEar.settings["aec"]
    tap
    assert_equal [[:start, :stop], false, 1], [@chip.calls, StackchanEar.listening?, StackchanCall.hang_ups]
    assert_equal 0, StackchanHome.presses
  end

  def test_the_microphone_is_off_once_muse_ends_the_call
    StackchanCall.ready = true
    tap
    StackchanCall.on = false
    @home.tick(@now += 60)
    @home.tick(@now += 60)
    assert_equal [:start, :stop], @chip.calls
    assert_equal 0, StackchanCall.hang_ups
    tap
    assert_equal 2, StackchanCall.starts
  end

  def test_a_call_that_does_not_start_leaves_the_microphone_off
    StackchanCall.ready = true
    StackchanCall.accepts = false
    tap
    assert_equal [[:start, :stop], false], [@chip.calls, StackchanEar.listening?]
  end

  def test_no_call_starts_while_the_last_one_still_ends_or_the_robot_speaks
    StackchanCall.ready = true
    tap
    tap
    tap
    StackchanCall.on = false
    StackchanVoice.state = StackchanVoice::WORKING
    tap
    assert_equal [:start, :stop], @chip.calls
  end

  def test_the_robot_says_nothing_of_its_own_during_a_call
    StackchanCall.ready = true
    tap
    Muse.asked << ["robot.say", { "text" => "やあ" }]
    @home.tick(@now += 60)
    assert_equal [], StackchanVoice.said
    assert_equal [{ "done" => false }], Muse.answers
  end

  def test_the_robot_is_at_home_only_when_the_firmware_started_so
    assert_false @robot.at_home?
    StackchanHome.home = true
    assert_true @robot.at_home?
  end
end
