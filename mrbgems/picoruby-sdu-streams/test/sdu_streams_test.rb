class SduStreamsTest < Picotest::Test
  TOP = 0x7FFFFFFF

  def test_the_bytes_are_the_ones_of_the_document
    assert_equal [0, 97], SduStreams.datagram("a").bytes
    assert_equal [1, 1, 2, 3, 4, 97], SduStreams.stream(0x01020304, "a").bytes
    assert_equal [2, 0, 0, 0, 7], SduStreams.stream(7, "", true).bytes
    assert_equal [3, 0, 0, 0, 7, 0, 0, 0, 1], SduStreams.reset(7, 1).bytes
    assert_equal [4, 0, 0, 0, 7, 0, 0, 1, 0], SduStreams.stop(7, 256).bytes
    assert_equal [5, 0, 0, 3, 3], SduStreams.close(0x303).bytes
  end

  def test_what_was_packed_comes_back
    assert_equal [SduStreams::DATAGRAM, 0, "\x00\xFF"], SduStreams.unpack(SduStreams.datagram("\x00\xFF"))
    assert_equal [SduStreams::STREAM, TOP, "abc"], SduStreams.unpack(SduStreams.stream(TOP, "abc"))
    assert_equal [SduStreams::LAST, 3, ""], SduStreams.unpack(SduStreams.stream(3, "", true))
    assert_equal [SduStreams::RESET, 7, TOP], SduStreams.unpack(SduStreams.reset(7, TOP))
    assert_equal [SduStreams::STOP, 7, 5], SduStreams.unpack(SduStreams.stop(7, 5))
    assert_equal [SduStreams::CLOSE, 0, 9], SduStreams.unpack(SduStreams.close(9))
  end

  def test_what_is_no_packet_is_told
    ["", "\x06", "\x01\x00\x00\x00", "\x03\x00\x00\x00\x07\x00", "\x05\x00\x00\x00\x00\x00", "\x01\x80\x00\x00\x00a"].each do |packet|
      assert_nil SduStreams.unpack(packet)
    end
  end

  def test_what_does_not_fit_is_refused
    assert_raise(ArgumentError) { SduStreams.stream(-1, "a") }
    assert_raise(ArgumentError) { SduStreams.close(-1) }
  end
end
