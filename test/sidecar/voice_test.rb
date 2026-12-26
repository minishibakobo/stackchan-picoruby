class SidecarVoiceTest < Picotest::Test
  def device_decode(byte)
    u = (~byte) & 0xFF
    t = ((u & 0x0F) << 3) + StackchanSidecar::Ulaw::BIAS
    t <<= ((u & 0x70) >> 4)
    (u & 0x80) != 0 ? (StackchanSidecar::Ulaw::BIAS - t) : (t - StackchanSidecar::Ulaw::BIAS)
  end

  def test_silence_encodes_to_0xff
    assert_equal 0xFF, StackchanSidecar::Ulaw.encode_sample(0)
    assert_equal 0, device_decode(0xFF)
  end

  def test_the_device_decoder_keeps_the_sign_and_a_bounded_error
    s = -32635
    while s <= 32635
      d = device_decode(StackchanSidecar::Ulaw.encode_sample(s))
      assert (s <=> 0) * (d <=> 0) >= 0
      assert (d - s).abs <= (s.abs / 16) + 132
      s += 137
    end
  end

  def test_encode_pcm_writes_one_byte_per_sample_and_gain_softens
    pcm = [20000, 0, -20000, 32000].pack("s<*")
    assert_equal 4, StackchanSidecar::Ulaw.encode_pcm(pcm).bytesize
    loud = device_decode(StackchanSidecar::Ulaw.encode_pcm(pcm, 1.0).getbyte(0)).abs
    soft = device_decode(StackchanSidecar::Ulaw.encode_pcm(pcm, 0.25).getbyte(0)).abs
    assert soft < loud
  end
end
