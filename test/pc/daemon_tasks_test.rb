class DaemonTasksTest < Picotest::Test
  class OneCallerIsLong
    attr_reader :served

    def initialize
      @callers = [:long, :short, :short]
      @served  = []
    end

    def alive?
      !@callers.empty?
    end

    def accept
      caller = @callers.shift
      if caller == :long
        Task.pass while @served.size < 2
      end
      @served << caller
    end
  end

  PASSES = 10

  def setup
    FakeClock.reset(0)
    @ble = FakeBleClient.new
    link = StackChan::Controller::Link.new(central: @ble, clock: -> { FakeClock.now }, log: ->(line) {})
    @daemon = StackChan::Controller::Daemon.new(link: link, central: @ble, log: ->(line) {})
    @tasks = []
  end

  def teardown
    i = 0
    while i < @tasks.size
      @tasks[i].terminate
      i += 1
    end
  end

  def pass_tasks
    i = 0
    while i < PASSES
      Task.pass
      i += 1
    end
  end

  def test_the_tick_task_keeps_ticking_past_its_first_tick
    tick = @daemon.__send__(:start_tick)
    @tasks << tick
    pass_tasks
    assert_false tick.value.is_a?(NoMethodError)
    assert_true FakeClock.sleeps.size >= 2
  end

  def test_callers_are_answered_while_one_of_them_waits_for_its_action
    server = OneCallerIsLong.new
    @daemon.__send__(:answer, server)
    i = 0
    while i < 5
      pass_tasks
      i += 1
    end
    assert_equal [:short, :short, :long], server.served
  end
end
