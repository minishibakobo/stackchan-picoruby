class MoqtTest < Picotest::Test
  TOP = 0x7FFFFFFF

  def hex(bytes) = bytes.bytes.map { |byte| (256 + byte).to_s(16)[1, 2] }.join
  def bytes(hex) = (0...hex.size / 2).map { |at| hex[at * 2, 2].to_i(16).chr }.join
  def heard(message) = MOQT::Control.new.feed(message)

  def refused
    yield
    nil
  rescue MOQT::Error => e
    e.message
  end

  def test_the_bytes_are_the_ones_moqt_js_writes
    assert_equal "af000f070d7069636f727562792d6d6f7174", hex(MOQT.setup("picoruby-moqt"))
    assert_equal "1d29030209737461636b6368616e046c6976650663616d657261020109f07fffffff000883e80680c81402",
                 hex(MOQT.publish(3, ["stackchan", "live"], "camera", 2, 1000, 200, MOQT::DESCENDING, TOP))
    assert_equal "070100", hex(MOQT.request_ok)
    assert_equal "05052000026e6f", hex(MOQT.request_error(0x20, 0, "no"))
    assert_equal "0b03020000", hex(MOQT.publish_done(2, 0, ""))
    assert_equal "0f01f07fffffff02100541", hex(MOQT.datagram(1, TOP, 5, "A"))
    assert_equal "7902f07fffffff000210050141", hex(MOQT.subgroup(2, TOP, 5, "A"))
  end

  def test_messages_come_back_wherever_they_are_cut
    stream = MOQT.setup("a") + MOQT.publish(1, ["b"], "c", 7, 1000, 0, MOQT::ASCENDING) + MOQT.request_ok +
             MOQT.request_error(3, 1, "d") + MOQT.publish_done(2, 9, "e")
    whole = [[MOQT::SETUP, "a"], [MOQT::PUBLISH, 1, ["b"], "c", 7, 1000, 0, MOQT::ASCENDING, nil], [MOQT::REQUEST_OK],
             [MOQT::REQUEST_ERROR, 3, 1, "d"], [MOQT::PUBLISH_DONE, 2, 9, "e"]]
    size = 1
    while size <= stream.bytesize
      control = MOQT::Control.new
      got = []
      at = 0
      while at < stream.bytesize
        got += control.feed(stream.byteslice(at, size))
        at += size
      end
      assert_equal whole, got
      size += 1
    end
  end

  def test_objects_come_back
    body = (0..255).map { |byte| byte.chr }.join
    assert_equal [1, TOP, 0, 9, 0, body], MOQT.read_datagram(MOQT.datagram(1, TOP, 9, body))
    subgroup = MOQT::Subgroup.new(300)
    sent = MOQT.subgroup(2, 5, TOP, body)
    assert_equal [], subgroup.feed(sent[0, 100].to_s)
    assert_equal "MOQT error 0x203", refused { subgroup.finish }
    assert_equal [[2, 5, 0, TOP, 0, body]], subgroup.feed(sent[100, 1000].to_s)
    assert_nil subgroup.finish
  end

  def test_what_cannot_be_read_says_why
    assert_equal "MOQT error 0x200", refused { MOQT.read_datagram("\x10") }
    assert_equal "MOQT error 0x305", refused { heard(bytes("0703011101")) }
    assert_equal "a part of MOQT that is not implemented here", refused { heard("\x03\x00") }
    assert_equal "larger than the room for it", refused { MOQT::Subgroup.new(8).feed(MOQT.subgroup(2, 5, 1, "123456789")) }
    assert_equal "larger than the room for it", refused { MOQT::Control.new(8).feed(MOQT.setup("123456789")) }
    assert_raise(RangeError) { MOQT.read_datagram(bytes("0801ff800000000000000000" + "41")) }
  end

  def test_what_cannot_be_written_is_refused
    assert_raise(ArgumentError) { MOQT.datagram(-1, 1, 1, "a") }
    assert_raise(ArgumentError) { MOQT.datagram(1, 1, 1, "") }
    assert_raise(ArgumentError) { MOQT.setup("a" * 1024) }
    assert_raise(ArgumentError) { MOQT.publish(1, ["b"], "c", 7, 1000, 256, MOQT::ASCENDING) }
    assert_raise(ArgumentError) { MOQT.publish(1, ["b"], "c", 7, 1000, 0, 3) }
    assert_raise(ArgumentError) { MOQT::Subgroup.new(0) }
  end
end
