require 'test/unit'
require_relative 'desk'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/camera'

class KernelCameraTest < Test::Unit::TestCase
  REST, CLOSE, BRING_UP, LOOK = 0, 1, 2, 3
  OFF, STARTING, ON, SHOOTING, STOPPING, FAILED = 0, 1, 2, 3, 4, 5

  def setup
    StackchanDesk.clear(5120)
    @camera = StackchanCameraLogic.new
  end

  def on
    @camera.start
    @camera.step
    @camera.brought_up("", 260)
    frame
  end

  def frame(ms = 40) = [@camera.step, @camera.seen(ms)]
  def report = @camera.report(7, 8)
  def states = [@camera.state, @camera.thumbnail, @camera.jpeg_size]

  def said(state, error: "none", init: 260, frames: 0, dropped: 0, frame_ms: 0, jpeg_ms: 0, jpeg: 0, stack: 0)
    "#{state},error:#{error},init_ms:#{init},frames:#{frames},dropped:#{dropped},frame_ms:#{frame_ms},jpeg_ms:#{jpeg_ms},jpeg_bytes:#{jpeg}," \
      "stack_free:#{stack},internal_free:7,internal_least:8"
  end

  def test_a_new_camera_rests
    assert_equal [200, false, true, REST], [@camera.interval, @camera.up, @camera.needs_start?(200), @camera.step]
    assert_equal [OFF, -1, 0], states
    assert_equal said("off", init: 0), report
    assert_false @camera.shoot(60)
    @camera.stop
    assert_equal REST, @camera.step
  end

  def test_it_starts_looks_and_says_so
    assert_true @camera.needs_start?(500)
    @camera.start
    assert_equal [500, STARTING, false], [@camera.interval, @camera.state, @camera.needs_start?(300)]
    assert_equal [300, BRING_UP], [@camera.interval, @camera.step]
    assert_equal [STARTING, -1, 0], states
    @camera.brought_up("", 260)
    assert_equal [true, ON, -1], [@camera.up, @camera.state, @camera.thumbnail]
    assert_equal [LOOK, -1], frame(41)
    @camera.rested(9000)
    assert_equal [ON, 1, 0], states
    assert_equal said("on", frames: 1, frame_ms: 41, stack: 9000), report
  end

  def test_pictures_go_to_the_two_places_in_turn
    on
    assert_equal [0, 1], [@camera.slot, @camera.thumbnail]
    frame
    assert_equal [1, 0], [@camera.slot, @camera.thumbnail]
    frame
    assert_equal [0, 1], [@camera.slot, @camera.thumbnail]
  end

  def test_a_cell_is_the_mean_of_the_brightness_of_its_64_points
    random = Random.new(5)
    band = Array.new(5120) { random.rand(256) }
    means = (0...40).map { |x| (0...8).sum { |y| (0...8).sum { |i| band[y * 640 + (x * 8 + i) * 2] } } / 64 }
    StackchanDesk.bytes = band.pack("C*")
    @camera.shrink
    StackchanDesk.clear(42)
    @camera.line
    assert_equal means + [0, 0], StackchanDesk.bytes.bytes
  end

  def test_a_photo_is_taken_once_with_the_quality_asked_for
    on
    assert_equal [true, false], [@camera.shoot(60), @camera.shoot(70)]
    assert_equal [SHOOTING, 1, 0], states
    assert_equal [LOOK, 60], frame
    assert_true @camera.developed(5000, 300)
    assert_equal [ON, 0, 5000], states
    assert_equal said("on", frames: 2, frame_ms: 40, jpeg_ms: 300, jpeg: 5000), report
    assert_equal [LOOK, -1], frame
    assert_equal 5000, @camera.jpeg_size
    assert_true @camera.shoot(71)
    assert_equal [SHOOTING, 0, 0], [states[0], states[2], @camera.slot]
    assert_equal [LOOK, 71], frame
  end

  def test_a_photo_of_no_bytes_or_too_many_is_none
    on
    { 1 => [true, "none", 1], 65_536 => [true, "none", 65_536], 65_537 => [false, "jpeg_too_big", 0], 0 => [false, "jpeg", 0] }.each do |size, (kept, error, left)|
      @camera.shoot(60)
      frame
      assert_equal [kept, left, ON], [@camera.developed(size, 9), @camera.jpeg_size, @camera.state]
      assert_include report, ",error:#{error},"
      assert_include report, ",jpeg_ms:9,jpeg_bytes:#{size},"
    end
  end

  def test_a_frame_that_does_not_come_ends_the_shot
    on
    @camera.step
    @camera.dropped
    assert_equal said("on", frames: 1, dropped: 1, frame_ms: 40), report
    @camera.shoot(60)
    @camera.step
    @camera.dropped
    assert_equal [ON, 1, 0], states
    assert_equal said("on", error: "frame", frames: 1, dropped: 2, frame_ms: 40), report
    assert_true @camera.shoot(60)
  end

  def test_a_stop_hides_the_pictures_and_closes_the_camera
    on
    @camera.shoot(60)
    frame
    @camera.developed(5000, 300)
    @camera.stop
    assert_equal [STOPPING, -1, 0], states
    assert_equal [false, CLOSE], [@camera.shoot(60), @camera.step]
    @camera.closed
    assert_equal [OFF, -1, 0, false], [*states, @camera.up]
    assert_equal REST, @camera.step
    @camera.stop
    assert_equal REST, @camera.step
  end

  def test_a_stop_while_the_photo_is_made_keeps_none_of_it
    on
    @camera.shoot(60)
    frame
    @camera.stop
    assert_true @camera.developed(0, 300)
    assert_include report, ",error:none,"
    assert_include report, ",jpeg_ms:0,jpeg_bytes:0,"
    @camera.start
    assert_equal [STARTING, -1, 0], states
    assert_equal CLOSE, @camera.step
    @camera.closed
    assert_equal [STARTING, BRING_UP], [@camera.state, @camera.step]
    @camera.brought_up("", 200)
    assert_equal [ON, -1, 0], states
    assert_equal [LOOK, -1], frame
    assert_equal [ON, 1, 0], states
  end

  def test_a_stop_and_a_start_before_the_next_frame_hide_the_old_pictures
    on
    @camera.shoot(60)
    frame
    @camera.developed(5000, 300)
    @camera.stop
    @camera.start
    assert_equal [STARTING, -1, 0], states
    assert_true @camera.shoot(80)
    assert_false @camera.shoot(81)
    assert_equal CLOSE, @camera.step
    @camera.closed
    assert_equal BRING_UP, @camera.step
    @camera.brought_up("", 200)
    assert_equal SHOOTING, @camera.state
    assert_equal [LOOK, 80], frame
    @camera.developed(4000, 300)
    assert_equal [ON, 1, 4000], states
  end

  def test_a_stop_while_the_camera_closes_closes_it_again
    on
    @camera.stop
    @camera.step
    @camera.start
    @camera.stop
    @camera.closed
    assert_equal [CLOSE, OFF], [@camera.step, @camera.state]
    @camera.closed
    assert_equal REST, @camera.step
  end

  def test_a_stop_while_the_camera_comes_up_closes_it
    @camera.start
    @camera.step
    @camera.stop
    assert_equal STOPPING, @camera.state
    @camera.brought_up("", 260)
    assert_equal [STOPPING, CLOSE], [@camera.state, @camera.step]
    @camera.closed
    assert_equal OFF, @camera.state
  end

  def test_a_failed_start_is_tried_again_only_when_asked
    @camera.start
    assert_true @camera.shoot(60)
    @camera.step
    @camera.brought_up("no_sensor", 31)
    assert_equal [FAILED, -1, 0, false], [*states, @camera.up]
    assert_equal said("failed", error: "no_sensor", init: 31), report
    assert_equal [REST, false, true], [@camera.step, @camera.shoot(60), @camera.needs_start?(200)]
    @camera.start
    assert_equal [STARTING, BRING_UP], [@camera.state, @camera.step]
    assert_equal said("starting", init: 31), report
    @camera.brought_up("", 260)
    assert_equal [LOOK, -1], frame
    @camera.stop
    assert_equal STOPPING, @camera.state
  end

  def test_a_start_that_fails_after_a_new_start_was_asked_for_is_tried_again
    @camera.start
    @camera.step
    @camera.stop
    @camera.start
    @camera.brought_up("no_sensor", 31)
    assert_equal [STARTING, CLOSE], [@camera.state, @camera.step]
    @camera.closed
    assert_equal BRING_UP, @camera.step
  end

  def test_a_failed_start_that_was_stopped_is_off
    @camera.start
    @camera.step
    @camera.brought_up("no_sensor", 31)
    @camera.stop
    assert_equal OFF, @camera.state
  end

  def test_a_refusal_is_told_in_40_letters
    @camera.refuse("memory")
    assert_equal said("off", error: "memory", init: 0), report
    @camera.refuse("x" * 41)
    assert_include report, ",error:#{'x' * 40},"
  end

  def test_the_names_of_the_states
    names = { OFF => "off", STARTING => "starting", ON => "on", SHOOTING => "shooting", STOPPING => "stopping", FAILED => "failed" }
    names.each do |state, name|
      camera = StackchanCameraLogic.new
      camera.define_singleton_method(:state) { state }
      assert_equal name, camera.report(0, 0)[/\A\w+/]
    end
  end

  def test_a_mean_is_cut_to_a_whole_number
    StackchanDesk.bytes[0] = "\x3F".b
    StackchanDesk.bytes[16] = "\x40".b
    @camera.shrink
    @camera.line
    assert_equal [0, 1], StackchanDesk.bytes.bytes.first(2)
  end
end
