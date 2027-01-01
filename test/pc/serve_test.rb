class ServeTest < Picotest::Test
  class Capture
    attr_reader :out, :flushes

    def initialize
      @out = ""
      @flushes = 0
    end

    def write(text) = @out << text
    def flush = @flushes += 1
  end

  def controller
    StackChan.controller { |c| c.action(:wave) { |_s, _a| "OK wave" } }
  end

  def stderr_during
    saved = $stderr
    $stderr = Capture.new
    begin
      yield
      [$stderr.out, $stderr.flushes]
    ensure
      $stderr = saved
    end
  end

  def served(name_prefix)
    done = []
    daemon = Object.new
    daemon.define_singleton_method(:start) { done << :start }
    daemon.define_singleton_method(:join) { done << :join }
    app = controller
    app.define_singleton_method(:wire) { |**given| done << given; daemon }
    app.serve(port: 9000, host: "::1", name_prefix: name_prefix, voice: :voice)
    done
  end

  def test_serve_wires_a_real_or_a_fake_robot_then_starts_and_waits
    wired, *then_did = served("fake")
    assert_equal [FakeBleClient, :voice, 9000, "::1"], [wired[:central].class, wired[:voice], wired[:port], wired[:host]]
    assert_equal [:start, :join], then_did
    assert_equal StackChan::Controller::Central, served("StackChan")[0][:central].class
  end

  def test_what_the_daemon_has_to_say_goes_to_stderr
    log = served("fake")[0][:log]
    assert_equal ["[stackchand] hold over\n", 1], stderr_during { log.call("hold over") }
  end

  def test_without_a_place_to_print_the_actions_are_put_out
    said = []
    app = controller
    app.define_singleton_method(:puts) { |line| said << line }
    app.actions("")
    assert_equal ["connect\tconnect", "status\tstatus", "wave\twave"], said
  end

  def wire(app, **given)
    app.wire(central: FakeBleClient.new, **given)
  end

  def test_the_daemon_listens_on_8787_of_this_machine
    status = wire(controller).status
    assert_equal ["127.0.0.1", 8787], [status[:host], status[:port]]
    status = wire(controller, port: 9000, host: "::1").status
    assert_equal ["::1", 9000], [status[:host], status[:port]]
  end

  def daemon(log: nil)
    central = FakeBleClient.new
    link = StackChan::Controller::Link.new(central: central, clock: -> { 0 }, log: ->(_line) {})
    StackChan::Controller::Daemon.new(link: link, central: central, log: log)
  end

  def test_a_daemon_of_its_own_listens_on_8787_and_logs_to_stderr
    alone = daemon
    assert_equal ["127.0.0.1", 8787], [alone.status[:host], alone.status[:port]]
    said = stderr_during { alone.remote(nil) }
    assert_true said[0].start_with?("[stackchand] remote  NoMethodError: ")
    assert_equal 1, said[1]
  end

  class Server
    def alive? = false
  end

  def started(connect: ->(*) {})
    asked = []
    said = []
    begun = daemon(log: ->(line) { said << line })
    begun.instance_variable_get(:@ble).define_singleton_method(:connect) { connect.call; @connected = true; self }
    DRb.define_singleton_method(:start_service) { |uri, front| asked << [uri, front] }
    DRb.define_singleton_method(:primary_server) { Server.new }
    ticks = 0
    begun.define_singleton_method(:start_tick) { ticks += 1 }
    same = begun.start
    begun.join
    [same.equal?(begun), asked == [["druby://127.0.0.1:8787", begun]], ticks, said, begun.status[:link]]
  end

  def test_start_connects_then_answers_and_ticks
    assert_equal [true, true, 1, ["listening on druby://127.0.0.1:8787"], "held"], started
  end

  def test_start_goes_on_without_the_robot
    busy = started(connect: -> { raise StackChan::Controller::ConnectionError, "nobody" })
    assert_equal [true, true, 1, "busy"], [*busy[0, 3], busy[4]]
    assert_equal ["busy: #{StackChan::Controller::Link::BUSY_MESSAGE}", "listening on druby://127.0.0.1:8787"], busy[3]
    other = started(connect: -> { raise StackChan::Controller::OtherVersion, "another version" })
    assert_equal [["another version", "listening on druby://127.0.0.1:8787"], "released"], other[3, 2]
  end
end
