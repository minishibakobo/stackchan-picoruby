class DrbChannelTest < Picotest::Test
  DRX = 0x21; DTX = 0x24; DCCCD = 0x25

  class FakeServo
    attr_reader :writes
    attr_accessor :next_read, :last_read_error, :last_status
    def initialize; @writes = []; @next_read = 0; end
    def write_pos(pos, time_ms:, speed:); @writes << [pos, time_ms, speed]; end
    def read_pos; @next_read; end
    def enable_torque(_on); end
  end

  class Port
    attr_reader :notifies
    def initialize; @writes = {}; @notifies = []; end
    def queue_write(h, v); (@writes[h] ||= []) << v; end
    def pop_event(timeout_ms:); nil; end
    def event_popped; end
    def take_write(h); l = @writes[h]; l && l.shift; end
    def send_notification(h, f); @notifies << [h, f]; end
  end

  class NullTicker
    def tick(_now); end
  end

  class CentralLink
    def initialize(port, loop_)
      @port = port
      @loop = loop_
      @seen = 0
    end

    def send_chunk(bytes)
      @port.queue_write(DRX, bytes)
    end

    def poll
      @loop.tick
      while @seen < @port.notifies.length
        h, v = @port.notifies[@seen]
        @seen += 1
        return v if h == DTX
      end
      nil
    end
  end

  def setup
    @yaw = FakeServo.new
    @pitch = FakeServo.new
    @display = FakeDisplay.new
    @head = StackChan::Robot::Head.new(@yaw, @pitch)
    @dispatcher = RobotTables.dispatcher(
      display: @display, led: (@led = FakeLed.new), stdout: nil,
      head: @head
    )
    @port = Port.new
    @front = StackChan::Robot::Remote.new(@dispatcher, remote_handlers: {
      wave: ->(r, level) { r.head(yaw_left: level, time: 300) },
    }, head: @head)
    @channel = StackChan::Robot::DrbChannel.new(
      rx_handle: DRX, tx_handle: DTX, cccd_handle: DCCCD,
      responder: DRbBle::Responder.new(@front, allow: @front.exposed)
    )
    @loop = StackChan::Robot::LinkLoop.new(
      port: @port, ticker: NullTicker.new, on_packet: ->(_p) {},
      clock: -> { 0 }, drb: @channel, remote: @front
    )
    DRbBle.register("drbble://stackchan", CentralLink.new(@port, @loop), timeout_ms: 200)
    @remote = DRb::DRbObject.new_with_uri("drbble://stackchan")
  end

  def subscribe
    @port.queue_write(DCCCD, "\x01\x00")
    @loop.tick
  end

  def test_a_command_moves_head_and_returns_the_text_link_lines
    subscribe
    @yaw.next_read = 332
    @pitch.next_read = 781
    lines = @remote.command({ YL: 50, PU: 50, T: 2000 })
    assert_equal [[332, 2000, 0]], @yaw.writes
    assert_equal [[781, 2000, 0]], @pitch.writes
    assert_equal [".\n", "<YL_actual:50,PU_actual:50>\n"], lines
  end

  def test_the_robot_says_its_version_and_commit
    subscribe
    assert_equal ["<about:version:1.2.3,commit:abc1234>\n"], @remote.about
  end

  def test_bad_face_id_answers_the_error_line
    subscribe
    assert_equal ["?\n"], @remote.command({ "F" => 9 })
  end

  def test_nothing_is_notified_before_subscribe
    req = DRbBle::Writer.new
    DRb::DRbMessage.new(req).send_request(nil, :stack_free, [], nil)
    @port.queue_write(DRX, req.out)
    @loop.tick
    assert_equal [], @port.notifies
  end

  def test_service_reports_whether_the_central_wrote_to_the_drb_pair
    assert_equal false, @channel.service(@port)
    @port.queue_write(DCCCD, "\x01\x00")
    assert_equal true, @channel.service(@port)
    @port.queue_write(DRX, "\x00\x00")
    assert_equal true, @channel.service(@port)
    assert_equal false, @channel.service(@port)
  end

  def test_disconnect_drops_a_partial_request
    subscribe
    @port.queue_write(DRX, "\x00\x00")
    @loop.tick
    @loop.disconnected
    subscribe
    assert_equal ["?\n"], @remote.command({ "F" => 9 })
  end

  def test_replies_wait_for_a_new_subscribe_after_a_disconnect
    subscribe
    @loop.disconnected
    req = DRbBle::Writer.new
    DRb::DRbMessage.new(req).send_request(nil, :stack_free, [], nil)
    @port.queue_write(DRX, req.out)
    @loop.tick
    assert_equal [], @port.notifies.select { |n| n[0] == DTX }
  end

  def test_a_command_lights_the_leds
    subscribe
    assert_equal [".\n"], @remote.command({ L: 1, M: "s", S: "B", R: 10, G: 20, B: 30 })
    assert_equal [[:animate_side, [:both, 10, 20, 30, :solid]]], @led.calls
  end

  def test_exposed_is_the_built_ins_then_the_remote_handler_names
    assert_equal [:about, :command, :stack_free, :touches, :stream_open, :stream_push, :stream_finish, :stream_stop, :stream, :sounding,
                  :servo_health, :amp_volume, :memory, :say, :voice, :screen, :camera_start, :camera_stop,
                  :camera_shoot, :camera_size, :camera_part, :camera, :hear_open, :hear_read, :hear_stop, :hear_set,
                  :hear_probe, :hear_record, :hear_tape, :hear, :pace, :wave], @front.exposed
  end

  def test_a_remote_handler_can_yield_to_the_scheduler_when_called_through_the_responder
    front = StackChan::Robot::Remote.new(@dispatcher, remote_handlers: { passer: ->(_r) { Task.pass; :passed } })
    req = DRbBle::Writer.new
    DRb::DRbMessage.new(req).send_request(nil, :passer, [], nil)
    reply = DRbBle::Responder.new(front, allow: front.exposed).feed(req.out)
    assert_equal true, reply.include?("passed")
  end

  def test_a_remote_handler_is_a_real_method_of_its_own_front_only
    other = StackChan::Robot::Remote.new(@dispatcher)
    assert_equal true, @front.respond_to?(:wave)
    assert_equal false, other.respond_to?(:wave)
  end

  def test_a_remote_handler_receives_the_handle_and_the_arguments_and_moves_the_head
    subscribe
    assert_equal true, @remote.wave(50)
    assert_equal [[332, 300, 0]], @yaw.writes
  end

  def test_a_name_that_is_neither_built_in_nor_a_handler_is_not_exposed
    subscribe
    err = nil
    begin
      @remote.shake
    rescue => e
      err = e
    end
    assert_equal "NoMethodError: shake is not exposed", err.message
  end

  def test_a_handler_name_called_on_the_front_without_a_handler_table_raises_no_method_error
    front = StackChan::Robot::Remote.new(@dispatcher)
    assert_raise(NoMethodError) { front.wave(50) }
  end

  def test_stack_free_is_unknown_without_the_board_gem
    subscribe
    assert_equal ["<stack_free:unknown>\n"], @remote.stack_free
  end

  def test_stack_free_returns_the_same_lines_type_as_the_other_built_ins
    assert_equal StackChan::Robot::Remote::Lines, @front.stack_free.class
  end

  def test_memory_answers_the_heap_statistics_in_one_line
    subscribe
    lines = @remote.memory
    assert_equal 1, lines.size
    assert_true lines[0].start_with?("<memory:TOTAL:")
    assert_true lines[0].end_with?(">\n")
    assert_equal StackChan::Robot::Remote::Lines, @front.memory.class
  end

  def test_memory_with_gc_answers_the_same_line_after_collecting
    subscribe
    lines = @remote.memory("gc")
    assert_equal 1, lines.size
    assert_true lines[0].start_with?("<memory:")
  end

  def test_servo_health_reports_each_axis_error_and_status
    @yaw.last_read_error = :no_header
    @yaw.last_status = nil
    @pitch.last_read_error = nil
    @pitch.last_status = 0
    subscribe
    assert_equal ["<yaw_err:no_header,yaw_status:unknown,pitch_err:none,pitch_status:0>\n"], @remote.servo_health
  end

  def test_servo_health_without_a_head_answers_question_mark
    front = StackChan::Robot::Remote.new(@dispatcher, head: nil)
    assert_equal ["?\n"], front.servo_health
  end

  class CountingResponder
    attr_reader :resets

    def initialize(answer)
      @answer = answer
      @resets = 0
    end

    def reset = @resets += 1
    def feed(_data) = @answer
  end

  def test_an_answer_goes_out_chunk_by_chunk_and_nothing_after_it
    answer = (0...400).map { |i| (i % 251).chr }.join
    channel = StackChan::Robot::DrbChannel.new(rx_handle: DRX, tx_handle: DTX, cccd_handle: DCCCD,
                                               responder: CountingResponder.new(answer))
    @port.queue_write(DCCCD, "\x01\x00")
    @port.queue_write(DRX, "?")
    channel.service(@port)
    assert_equal DRbBle.chunks(answer).map { |chunk| [DTX, chunk] }, @port.notifies
    assert_true @port.notifies.size > 1
  end

  def test_only_an_unsubscribe_forgets_a_partial_request
    responder = CountingResponder.new("")
    channel = StackChan::Robot::DrbChannel.new(rx_handle: DRX, tx_handle: DTX, cccd_handle: DCCCD, responder: responder)
    resets = ["\x01\x00", "\x01\x00", "\x00\x00"].map do |value|
      @port.queue_write(DCCCD, value)
      channel.service(@port)
      responder.resets
    end
    assert_equal [0, 0, 1], resets
  end

  def test_memory_names_every_count_and_every_statistic
    PicoRubyVM.define_singleton_method(:memory_statistics) { { allocator: :LIBC, used: 1, free: 2 } }
    names = @front.memory[0].delete_prefix("<memory:").delete_suffix(">\n").split(",").map { |pair| pair.split(":") }
    counts = ObjectSpace.count_objects
    counted = [:TOTAL, :FREE, :T_STRING, :T_ARRAY, :T_HASH, :T_OBJECT, :T_DATA, :T_PROC, :T_ENV].select { |name| counts.key?(name) }
    assert_equal (counted + [:allocator, :used, :free]).map(&:to_s), names.map(&:first)
    assert_true names.all? { |pair| pair.size == 2 }
  end

  def test_memory_collects_only_when_it_is_asked_to
    starts = 0
    GC.define_singleton_method(:start) { starts += 1 }
    @front.memory
    assert_equal 0, starts
    @front.memory("gc")
    assert_equal 1, starts
  end

  def test_every_remote_handler_is_a_method
    front = StackChan::Robot::Remote.new(@dispatcher, remote_handlers: { one: ->(_r) { 1 }, two: ->(_r) { 2 }, three: ->(_r) { 3 } })
    assert_equal [1, 2, 3], [front.one, front.two, front.three]
  end

  def test_a_handler_never_replaces_a_method_of_the_front
    front = StackChan::Robot::Remote.new(@dispatcher, remote_handlers: { about: ->(_r) { :mine }, puts: ->(_r, _s) { :mine } })
    assert_equal ["<about:version:1.2.3,commit:abc1234>\n"], front.about
    assert_false front.respond_to?(:puts)
  end

  def test_only_the_last_sixteen_touches_are_kept
    16.times { |i| @front.push_touch(i, 0) }
    assert_equal (0..15).to_a, @front.touches
    18.times { |i| @front.push_touch(i, 0) }
    assert_equal (2..17).to_a, @front.touches
  end

  def test_a_lone_touch_is_forgotten_after_three_seconds
    @front.push_touch(1, 1000)
    @front.forget_touches(3999)
    assert_equal 1, @front.touches.size
    @front.push_touch(1, 1000)
    @front.forget_touches(4000)
    assert_equal [], @front.touches
  end

  def test_fetched_touches_take_their_times_with_them
    @front.push_touch(1, 0)
    @front.touches
    @front.push_touch(2, 2900)
    @front.forget_touches(3000)
    assert_equal [2], @front.touches
  end

  def test_the_first_round_of_the_vm_took_no_time
    @front.paced(1000)
    assert_equal ["<pace:rounds:1,slowest_ms:0,over_100_ms:0>\n"], @front.pace
    @front.paced(1000)
    assert_equal ["<pace:rounds:1,slowest_ms:0,over_100_ms:0>\n"], @front.pace
  end
end
