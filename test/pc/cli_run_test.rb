class CliRunTest < Picotest::Test
  CLI = StackChan::Controller::CLI
  ASKED = []

  class Pipe
    def initialize(said)
      @said = said
    end

    def read = @said
    def close = ASKED << :closed
  end

  class Capture
    attr_reader :out, :flushes

    def initialize
      @out = ""
      @flushes = 0
    end

    def write(text)
      @out << text
      text.bytesize
    end

    def flush = @flushes += 1
  end

  class Backend
    attr_reader :calls

    def initialize(stopped: false, result: { status: :ok, out: "OK", message: nil })
      @stopped = stopped
      @result = result
      @calls = []
    end

    def status
      raise IOError, "refused" if @stopped
      {}
    end

    def act(name, args)
      @calls << [name, args]
      args[0] == "sample" ? { status: :ok, out: @result[:readings].shift, message: nil } : @result
    end

    def actions = [[:face, "Face"]]

    def remote(name, args)
      @calls << [name, args]
      @result
    end
  end

  def setup
    FakeClock.reset(0)
    ASKED.clear
    DRb.define_singleton_method(:start_service) { ASKED << :service }
  end

  def captured
    saved = [$stdout, $stderr]
    $stdout = @out = Capture.new
    $stderr = @err = Capture.new
    begin
      yield
    ensure
      $stdout, $stderr = saved
    end
  end

  def run_with(backend, *argv)
    DRb::DRbObject.define_singleton_method(:new_with_uri) { |uri| ASKED << uri; backend }
    captured { CLI.run(argv) }
  end

  def test_a_verb_is_handed_to_the_backend_on_port_8787
    backend = Backend.new
    assert_equal 0, run_with(backend, "face", "joy")
    assert_equal [:service, "druby://127.0.0.1:8787"], ASKED
    assert_equal [["face", ["joy"]]], backend.calls
    assert_equal ["OK\n", 1], [@out.out, @out.flushes]
  end

  def test_no_verb_prints_the_usage
    assert_equal 1, run_with(Backend.new)
    assert_equal "Usage: stackchan <verb> [args]\nVerbs: connect, status, calibrate, remote, touch, face\n", @out.out
  end

  def test_a_backend_that_does_not_answer_fails_every_verb_but_status
    assert_equal [0, 1, 1], [["status"], ["face"], []].map { |argv| run_with(Backend.new(stopped: true), *argv) }
    assert_equal "#{CLI::NOT_RUNNING_MESSAGE}\n", @out.out
    assert_equal "stackchan: attach failed: IOError: refused\n", @err.out
  end

  def converting(said)
    IO.define_singleton_method(:popen) { |command| ASKED << command; Pipe.new(said) }
  end

  def test_a_sound_file_is_converted_for_the_robot
    FakeClock.reset(12_345)
    converting("exit:0\n")
    wav = "/tmp/stackchan-play-12345.wav"
    assert_equal wav, CLI.to_wav("it's.mp3")
    assert_equal ["afconvert -f WAVE -d LEI16@8000 -c 1 'it'\\''s.mp3' #{wav} 2>&1; echo exit:$?", :closed], ASKED
  end

  def test_a_sound_file_that_does_not_convert_says_why
    converting("no such file\nexit:1\n")
    assert_nil captured { CLI.to_wav("x") }
    assert_equal "stackchan: no such file\nexit:1\n", @err.out
  end

  def test_quotes_at_both_ends_survive_the_shell
    assert_equal "''\\''a'\\'''", CLI.quoted("'a'")
  end

  def printed(backend, *argv)
    code = captured { CLI.new(backend).dispatch(argv[0], argv[1, argv.size]) }
    [code, @out.out]
  end

  def test_verbs_without_what_they_need_say_how_they_are_used
    backend = Backend.new
    assert_equal [0, "remote command KEY=VALUE ... | remote NAME [ARG ...]\n"], printed(backend, "remote")
    assert_equal [1, "play FILE [TITLE]\n"], printed(backend, "play")
    assert_equal [0, "touch <listen>\n"], printed(backend, "touch")
    assert_equal [0, "touch <listen>\n"], printed(backend, "touch", "watch")
    assert_equal [], backend.calls
  end

  def test_remote_makes_one_frame_only_when_every_word_is_a_pair
    backend = Backend.new
    printed(backend, "remote", "command", "text=a=b", "F=1")
    printed(backend, "remote", "hear_set", "aec", "x=1")
    printed(backend, "remote", "pace")
    assert_equal [["command", [{ "text" => "a=b", "F" => "1" }]], ["hear_set", ["aec", "x=1"]], ["pace", []]], backend.calls
  end

  def test_a_title_goes_with_the_sound
    backend = Backend.new
    cli = CLI.new(backend, to_wav: ->(_path) { "/tmp/a.wav" }, delete: ->(_path) {})
    captured { cli.dispatch("play", ["music/a.mp3", "うた"]) }
    assert_equal [["play", ["/tmp/a.wav", "うた"]]], backend.calls
  end

  def test_listening_ends_by_the_time_since_it_began
    FakeClock.reset(50_000)
    backend = Backend.new
    backend.define_singleton_method(:poll_touch) { nil }
    assert_equal 1, printed(backend, "touch", "listen", "--timeout", "1")[0]
    assert_equal 51_000, FakeClock.now
  end

  def calibrating(readings, *argv)
    backend = Backend.new(result: { status: :ok, out: "OK", message: nil, readings: readings })
    cli = CLI.new(backend)
    asked = 0
    cli.define_singleton_method(:gets) { asked += 1 }
    code = captured { cli.dispatch("calibrate", argv) }
    @asked = asked
    @backend = backend
    code
  end

  def readings(yaw_delta)
    [[482, 633], [192, 633], [782, 633], [482, 337], [482 + yaw_delta, 633]].map { |yaw, pitch| { yaw_raw: yaw, pitch_raw: pitch } }
  end

  PROMPTS = [
    "[2/6] Align FORWARD: head level, LCD facing operator. Press Enter...",
    "[3/6] LEFT MAX (90 deg): LCD faces operator's RIGHT. Press Enter...",
    "[4/6] RIGHT MAX (90 deg): LCD faces operator's LEFT. Press Enter...",
    "[5/6] UP MAX (90 deg): LCD faces ceiling. Press Enter...",
    "[6/6] Re-align FORWARD for verification. Press Enter...",
  ]

  ANCHORS = "\nSERVO_YAW_ZERO=482\nSERVO_PITCH_ZERO=633\nYAW_RANGE_RAW=290\nPITCH_RANGE_RAW=296\n\n"

  def test_a_calibration_asks_for_each_pose_and_prints_the_anchors
    assert_equal 0, calibrating(readings(3), "--engage-torque", "--format", "env")
    poses = PROMPTS.zip(readings(3)).map { |prompt, at| "#{prompt}   reading yaw_raw=#{at[:yaw_raw]} pitch_raw=#{at[:pitch_raw]}\n" }
    assert_equal "[1/6] <torque:off>...\n  ACK\n#{poses.join}[engage] <torque:on> sent.\n#{ANCHORS}", @out.out
    assert_equal 5, @asked
    assert_true @out.flushes > 5
  end

  def test_a_front_that_moved_is_warned_about_and_one_that_moved_far_fails
    assert_equal 0, calibrating(readings(4), "--format", "env")
    assert_true @out.out.end_with?("#{ANCHORS}[WARN] verify delta exceeded 3; review before paste.\n")
    assert_equal 7, calibrating(readings(11), "--format", "env")
    assert_true @out.out.end_with?("#{ANCHORS}[FAIL] verify delta exceeded 10; incomplete.\n")
  end

  def test_words_between_the_options_are_passed_over
    calibrating(readings(0), "now", "--samples", "5")
    assert_equal ["sample", "5"], @backend.calls[1][1]
  end

  def test_aligning_says_when_the_robot_is_ready
    assert_equal 0, calibrating([], "--align-only")
    assert_equal "[1/3] <torque:off>...\n  ACK\n" \
                 "[2/3] Align FORWARD (LCD facing operator), press Enter (Ctrl-C aborts)... " \
                 "[3/3] <torque:on>...\n  ACK\n[done] Ready for operation.\n", @out.out
  end

  def test_an_operator_who_gives_up_leaves_the_torque_off
    backend = Backend.new
    cli = CLI.new(backend)
    cli.define_singleton_method(:gets) { raise Interrupt, "" }
    assert_equal 7, captured { cli.dispatch("calibrate", []) }
    assert_equal "[INTERRUPT] operator aborted calibration; torque remains off.\n", @err.out
    assert_equal [1, [["begin"]]], [@err.flushes, backend.calls.map(&:last)]
  end
end
