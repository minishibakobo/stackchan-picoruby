class LiveChunkTest < Picotest::Test
  TOP = 0x7FFFFFFF

  def sound(number, body = "s#{number}") = LiveChunk.pack(LiveChunk::SOUND, number, number % 1000 * 32, body)
  def picture(number, body = "p#{number}") = LiveChunk.pack(LiveChunk::PICTURE, number, number % 1000 * 100, body)

  def bodies(chunks) = chunks.map { |chunk| chunk[3] }

  def setup
    @reader = LiveChunk::Reader.new(1000)
  end

  def test_the_16_bytes_before_a_body_are_the_ones_of_the_document
    packed = LiveChunk.pack(LiveChunk::PICTURE, 0x01020304, 0x05060708, "abc")
    assert_equal [76, 67, 1, 2, 4, 3, 2, 1, 8, 7, 6, 5, 3, 0, 0, 0, 97, 98, 99], packed.bytes
  end

  def test_what_was_packed_comes_back
    body = (0..255).map { |byte| byte.chr }.join
    assert_equal [[LiveChunk::SOUND, 7, 224, "s7"], [LiveChunk::PICTURE, TOP, TOP, body], [LiveChunk::SOUND, 8, 256, ""]],
                 @reader.feed(sound(7) + LiveChunk.pack(LiveChunk::PICTURE, TOP, TOP, body) + sound(8, ""))
    assert_equal 0, @reader.skipped
  end

  def test_it_does_not_matter_where_the_bytes_were_cut
    stream = picture(1, "x" * 40) + sound(1) + picture(2)
    size = 1
    while size <= stream.bytesize
      reader = LiveChunk::Reader.new(40)
      got = []
      at = 0
      while at < stream.bytesize
        got += reader.feed(stream.byteslice(at, size))
        at += size
      end
      assert_equal ["x" * 40, "s1", "p2"], bodies(got)
      size += 1
    end
  end

  def test_a_gap_is_counted_for_its_kind_and_a_late_or_repeated_one_is_left_out
    assert_equal %w[p1 s1 p4 s2 p5], bodies(@reader.feed(picture(1) + sound(1) + picture(4) + picture(3) + sound(2) + picture(4) + picture(5)))
    assert_equal [2, 0], [@reader.missing(LiveChunk::PICTURE), @reader.missing(LiveChunk::SOUND)]
    assert_equal [2, 0], [@reader.late(LiveChunk::PICTURE), @reader.late(LiveChunk::SOUND)]
  end

  def test_the_numbers_go_on_from_the_highest_to_zero
    assert_equal %w[a b c], bodies(@reader.feed(picture(TOP - 1, "a") + picture(TOP, "b") + picture(0, "c")))
    assert_equal [0, 0], [@reader.missing(LiveChunk::PICTURE), @reader.late(LiveChunk::PICTURE)]
    assert_equal [], @reader.feed(picture(TOP))
  end

  def test_after_bytes_that_are_no_chunk_the_next_chunk_is_found
    torn = picture(2, "y" * 30).byteslice(20, 26)
    assert_equal %w[p1 s1 p3], bodies(@reader.feed(picture(1) + torn + sound(1) + "LCL" + picture(3)))
    assert_equal 29, @reader.skipped
    assert_equal 1, @reader.missing(LiveChunk::PICTURE)
  end

  def test_a_chunk_longer_than_the_room_or_of_an_unknown_kind_or_version_is_passed_over
    small = LiveChunk::Reader.new(4)
    assert_equal %w[s2], bodies(small.feed(sound(1, "12345") + sound(2)))
    [3, 2].each { |at| other = sound(1); other.setbyte(at, 9); assert_equal %w[s2], bodies(LiveChunk::Reader.new(4).feed(other + sound(2))) }
  end

  def test_what_does_not_fit_the_form_is_refused
    [[0, 1, 1], [3, 1, 1], [1, -1, 1], [1, 1, -1]].each do |kind, number, time_ms|
      assert_raise(ArgumentError) { LiveChunk.pack(kind, number, time_ms, "") }
    end
    assert_raise(ArgumentError) { @reader.missing(3) }
    assert_raise(ArgumentError) { LiveChunk::Reader.new(-1) }
  end
end
