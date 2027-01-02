require 'test/unit'
require_relative 'desk'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/adpcm'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/stream'
require_relative '../mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller/adpcm'

class KernelStreamTest < Test::Unit::TestCase
  OVER, SOUND, SILENCE = 0, 1, 2

  def setup
    StackchanDesk.clear
    @stream = StackchanStreamLogic.new
    @random = Random.new(4)
  end

  def bytes(count) = @random.bytes(count)

  def push(data)
    StackchanDesk.bytes = data.b
    @stream.push(data.bytesize)
  end

  def block
    StackchanDesk.clear(256)
    assert_equal SOUND, @stream.step
    StackchanDesk.bytes.unpack('s<*')
  end

  def wave(data) = StackChan::Controller::Adpcm.decode("\0\0\0\0".b + data).unpack('s<*')
  def steps(count) = Array.new(count) { @stream.step }

  def steps_to_the_end
    found = []
    found << @stream.step until found.last == OVER
    found
  end

  def test_nothing_is_taken_before_it_is_open
    assert_equal [-1, false, false], [push("a"), @stream.finish, @stream.stop]
    assert_equal "idle,late:0,gone:0,played_ms:0,cut:0", @stream.report
    assert_equal [true, false], [@stream.open, @stream.open]
    assert_equal "playing,late:0,gone:0,played_ms:0,cut:0", @stream.report
  end

  def test_a_push_says_how_much_more_fits
    @stream.open
    assert_equal [32_768, 32_758, 0, -1, 0], [0, 10, 32_758, 1, 0].map { |count| push(bytes(count)) }
    block
    assert_equal [-1, 0], [push(bytes(65)), push(bytes(64))]
    assert_equal [true, -1], [@stream.finish, push("")]
  end

  def test_the_sound_begins_with_4096_bytes
    @stream.open
    push(bytes(4095))
    assert_equal [SILENCE, SILENCE], steps(2)
    push("a")
    block
  end

  def test_what_goes_in_comes_out_in_order_around_the_ring
    @stream.open
    first = bytes(30_016)
    second = bytes(30_000)
    push(first)
    heard = Array.new(440) { block }.flatten
    push(second)
    @stream.finish
    heard += Array.new(498) { block }.flatten
    all = first + second
    assert_equal wave(all), heard.first(all.bytesize * 2)
    assert_equal [0], heard.drop(all.bytesize * 2).uniq
    assert_equal 938 * 128, heard.size
    assert_equal "playing,late:0,gone:0,played_ms:15008,cut:0", @stream.report
    assert_equal [SILENCE] * 14 + [OVER, OVER], steps(16)
  end

  def test_a_late_sender_is_awaited_until_2048_bytes_are_there
    @stream.open
    push(bytes(4096 + 63))
    64.times { block }
    assert_equal [SILENCE, SILENCE], steps(2)
    assert_match(/late:1,gone:0,played_ms:1024,/, @stream.report)
    push(bytes(1984))
    assert_equal SILENCE, @stream.step
    push("a")
    32.times { block }
    assert_equal SILENCE, @stream.step
    assert_match(/late:2,gone:0,played_ms:1536,/, @stream.report)
  end

  def test_the_end_that_comes_after_the_sound_ran_dry_leads_to_silence
    @stream.open
    push(bytes(4096))
    64.times { block }
    @stream.step
    @stream.finish
    assert_equal [SILENCE] * 14 + [OVER], steps(15)
  end

  def test_the_end_that_comes_with_the_last_bytes_plays_them
    @stream.open
    push(bytes(4096 + 3))
    @stream.finish
    64.times { block }
    assert_equal [0], block.drop(12).uniq
    assert_equal [SILENCE] * 14 + [OVER], steps(15)
  end

  def test_a_sender_that_is_gone_for_5_seconds_ends_the_sound
    @stream.open
    found = steps_to_the_end
    assert_equal [1 + 312 + 14, [SILENCE]], [found.size - 1, found[0...-1].uniq]
    assert_equal "playing,late:0,gone:1,played_ms:0,cut:0", @stream.report
  end

  def test_every_byte_that_comes_makes_the_wait_begin_anew
    @stream.open
    steps(313)
    push("a")
    steps(313)
    assert_match(/gone:0/, @stream.report)
    @stream.step
    assert_match(/gone:1/, @stream.report)
  end

  def test_a_sender_that_is_late_has_5_seconds_again
    @stream.open
    steps(200)
    push(bytes(4096))
    64.times { block }
    steps(313)
    assert_match(/late:1,gone:0/, @stream.report)
    @stream.step
    assert_match(/late:1,gone:1/, @stream.report)
  end

  def test_what_was_there_before_the_wait_is_no_news
    @stream.open
    push(bytes(4096 + 10))
    64.times { block }
    steps(313)
    assert_match(/late:1,gone:0/, @stream.report)
    @stream.step
    assert_match(/late:1,gone:1/, @stream.report)
  end

  def test_a_stop_plays_no_more_of_the_ring
    @stream.open
    push(bytes(8192))
    block
    assert_true @stream.stop
    assert_equal [SILENCE] * 14 + [OVER], steps(15)
    assert_equal(-1, push("a"))
  end

  def test_it_opens_again_as_if_new
    @stream.open
    push(bytes(4096 + 30))
    64.times { block }
    steps(400)
    @stream.stop
    @stream.close(true)
    assert_equal "idle,late:1,gone:1,played_ms:1024,cut:1", @stream.report
    assert_true @stream.open
    assert_equal "playing,late:0,gone:0,played_ms:0,cut:0", @stream.report
    data = bytes(4096)
    assert_equal 32_768 - 4096, push(data)
    assert_equal wave(data), Array.new(64) { block }.flatten
    @stream.finish
    assert_equal [SILENCE] * 14 + [OVER], steps(15)
    @stream.close(false)
    assert_equal "idle,late:0,gone:0,played_ms:1024,cut:0", @stream.report
  end

  def test_it_opens_again_after_a_stop_in_the_middle
    @stream.open
    push(bytes(5000))
    3.times { block }
    @stream.stop
    @stream.step
    @stream.close(false)
    @stream.open
    assert_equal SILENCE, @stream.step
    data = bytes(4096)
    push(data)
    assert_equal wave(data), Array.new(64) { block }.flatten
  end
end
