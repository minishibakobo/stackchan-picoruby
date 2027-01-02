class DRbBleTest < Picotest::Test
  class Front
    def servo(opts)
      [opts[:yaw_left], opts[:pitch_up]]
    end

    def face(name)
      "face:#{name}"
    end

    def echo(s)
      s
    end

    def measure(text, bytes)
      [text.size, text, bytes.bytesize, bytes.getbyte(200), 300]
    end

    def boom
      raise ArgumentError, "bad"
    end
  end

  ALLOW = [:servo, :face, :echo, :measure, :boom]

  class LoopbackLink
    attr_reader :sent

    def initialize(responder, chunk)
      @responder = responder
      @chunk = chunk
      @sent = []
      @inbox = []
    end

    def send_chunk(bytes)
      @sent << bytes
      reply = @responder.feed(bytes)
      parts = DRbBle.chunks(reply, @chunk)
      i = 0
      while i < parts.length
        @inbox << parts[i]
        i += 1
      end
    end

    def poll
      @inbox.shift
    end
  end

  class SilentLink
    attr_reader :polls

    def initialize
      @polls = 0
    end

    def send_chunk(_bytes); end

    def poll
      @polls += 1
      nil
    end
  end

  def setup
    @responder = DRbBle::Responder.new(Front.new, allow: ALLOW)
    @link = LoopbackLink.new(@responder, 20)
    DRbBle.register("drbble://stackchan", @link)
    @remote = DRb::DRbObject.new_with_uri("drbble://stackchan")
  end

  def waits_of_a_silent_call(**timeout)
    waits = []
    DRbBle::Socket.define_method(:sleep_ms) { |ms| waits << ms }
    link = SilentLink.new
    DRbBle.register("drbble://silent", link, **timeout)
    err = nil
    begin
      DRb::DRbObject.new_with_uri("drbble://silent").face("joy")
    rescue DRb::DRbConnError => e
      err = e
    end
    [waits, link.polls, err.message]
  end

  class ReplyReader
    def initialize(buf)
      @buf = buf
      @pos = 0
    end

    def read(n)
      raise "short reply" if @pos + n > @buf.bytesize
      @pos += n
      @buf.byteslice(@pos - n, n)
    end
  end

  def request_bytes(msg_id, args)
    w = DRbBle::Writer.new
    DRb::DRbMessage.new(w).send_request(nil, msg_id, args, nil)
    w.out
  end

  def decode_reply(bytes)
    DRb::DRbMessage.new(ReplyReader.new(bytes)).recv_reply
  end

  def test_chunks_splits_at_size
    assert_equal ["abc", "de"], DRbBle.chunks("abcde", 3)
    assert_equal [], DRbBle.chunks("", 3)
  end

  def test_call_round_trips_through_drb_object
    assert_equal "face:joy", @remote.face("joy")
  end

  def test_hash_argument_and_array_result
    assert_equal [50, 30], @remote.servo({ yaw_left: 50, pitch_up: 30 })
  end

  def test_request_leaves_as_small_chunks
    @remote.echo("x" * 400)
    assert_true @link.sent.length >= 3
    i = 0
    while i < @link.sent.length
      assert_true @link.sent[i].bytesize <= 180
      i += 1
    end
    assert_equal 180, @link.sent[0].bytesize
    assert_equal request_bytes(:echo, ["x" * 400]), @link.sent.join
  end

  def test_large_payload_survives_both_directions
    s = "0123456789" * 50
    assert_equal s, @remote.echo(s)
  end

  def test_japanese_text_and_raw_bytes_arrive_as_they_were_sent
    bytes = (0..255).to_a.pack("C*")
    assert_equal [9, "ぼくスタックチャン", 256, 200, 300], @remote.measure("ぼくスタックチャン", bytes)
  end

  def test_responder_waits_for_the_whole_request_and_keeps_no_leftover
    req = request_bytes(:face, ["smile"])
    i = 0
    while i < req.bytesize - 1
      assert_equal "", @responder.feed(req.byteslice(i, 1))
      i += 1
    end
    reply = @responder.feed(req.byteslice(req.bytesize - 1, 1))
    assert_equal [true, "face:smile"], decode_reply(reply)
    assert_equal [true, "face:a"], decode_reply(@responder.feed(request_bytes(:face, ["a"])))
  end

  def test_two_requests_in_one_write_get_two_replies
    reply = @responder.feed(request_bytes(:face, ["a"]) + request_bytes(:face, ["b"]))
    r = ReplyReader.new(reply)
    m = DRb::DRbMessage.new(r)
    assert_equal [true, "face:a"], m.recv_reply
    assert_equal [true, "face:b"], m.recv_reply
  end

  def test_method_outside_allow_list_is_refused
    reply = @responder.feed(request_bytes(:instance_variables, []))
    ok, msg = decode_reply(reply)
    assert_false ok
    assert_equal "NoMethodError: instance_variables is not exposed", msg
  end

  def test_exception_in_front_becomes_remote_error
    said = nil
    begin
      @remote.boom
    rescue => e
      said = e.message
    end
    assert_equal "ArgumentError: bad", said
  end

  def test_reset_drops_partial_request
    req = request_bytes(:face, ["x"])
    @responder.feed(req.byteslice(0, 5))
    @responder.reset
    assert_equal [true, "face:x"], decode_reply(@responder.feed(req))
  end

  def test_silent_peer_times_out
    assert_equal [[20, 20], 3, "drbble: no reply in 40 ms"], waits_of_a_silent_call(timeout_ms: 40)
    assert_equal [[20, 20, 20], 4, "drbble: no reply in 41 ms"], waits_of_a_silent_call(timeout_ms: 41)
  end

  def test_a_link_registered_without_a_limit_waits_3_s
    waits, polls, message = waits_of_a_silent_call
    assert_equal [3_000, 151, "drbble: no reply in 3000 ms"], [waits.sum, polls, message]
  end

  def test_unregistered_uri_is_bad_uri
    err = nil
    begin
      DRb::DRbObject.new_with_uri("drbble://nobody").face("joy")
    rescue DRb::DRbBadURI => e
      err = e
    end
    assert_equal "drbble: no link registered for drbble://nobody", err.message
  end

  def test_garbage_is_dropped_and_the_next_request_still_answers
    assert_equal "", @responder.feed("\x00\x00\x00\x03xyz")
    assert_equal [true, "face:ok"], decode_reply(@responder.feed(request_bytes(:face, ["ok"])))
  end

  def packed(*fields)
    fields.map { |field| (data = Marshal.dump(field)) && [data.bytesize].pack("N") + data }.join
  end

  def assert_dropped(bytes)
    assert_equal "", @responder.feed(bytes)
    assert_equal [true, "face:ok"], decode_reply(@responder.feed(request_bytes(:face, ["ok"])))
  end

  def test_an_empty_message_is_dropped_at_once
    assert_dropped("\x00\x00\x00\x00")
  end

  def test_a_request_whose_name_or_count_is_something_else_is_dropped
    assert_dropped(packed(nil, 5))
    assert_dropped(packed(nil, "face", "1"))
    assert_dropped(packed(nil, "face", -1))
  end

  def request_of(size)
    request = request_bytes(:echo, ["x" * 3000])
    request = request_bytes(:echo, ["x" * (3000 + size - request.bytesize)])
    assert_equal size, request.bytesize
    request
  end

  def test_a_request_may_be_4096_bytes_short_of_its_end_and_no_more
    2.times do
      request = request_of(4097)
      assert_equal "", @responder.feed(request.byteslice(0, 4096))
      assert_equal 3000 + 4097 - request_bytes(:echo, ["x" * 3000]).bytesize, decode_reply(@responder.feed(request.byteslice(4096, 1)))[1].bytesize
      assert_dropped(request_of(4098).byteslice(0, 4097))
    end
  end

  def test_a_request_that_never_completes_is_dropped_past_the_limit
    @responder.feed("\x00\x0f\xff\xff")
    @responder.feed("x" * DRbBle::Responder::MAX_REQUEST)
    assert_equal [true, "face:ok"], decode_reply(@responder.feed(request_bytes(:face, ["ok"])))
  end
end
