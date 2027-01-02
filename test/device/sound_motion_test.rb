class SoundMotionTest < Picotest::Test
  class Sound
    attr_accessor :sounding, :sound_level

    def initialize
      @sounding = false
      @sound_level = 0
    end
  end

  def setup
    @display = FakeDisplay.new
    @led = FakeLed.new
    @dispatcher = RobotTables.dispatcher(display: @display, led: @led, stdout: nil)
    @sound = Sound.new
    @motion = StackChan::Robot::SoundMotion.new(display: @display, led: @led, dispatcher: @dispatcher, remote: @sound)
  end

  def lights
    @led.calls.select { |c| c.first == :glow }.map(&:last)
  end

  def mouth_heights
    @display.calls.select { |c| c.first == :draw_rect && c.last[4] == StackChan::Robot::Face::MOUTH_COLOR }.map { |c| c.last[3] }
  end

  def test_nothing_moves_without_a_sound
    assert_false @motion.tick(0)
    assert_equal [], @display.calls
    assert_equal [], @led.calls
  end

  def test_a_louder_sound_opens_the_mouth_wider_and_shines_brighter
    @sound.sounding = true
    @sound.sound_level = 25
    assert_true @motion.tick(0)
    @sound.sound_level = 100
    @motion.tick(100)
    assert_true mouth_heights[0] < mouth_heights[1]
    assert_true lights[0].max < lights[1].max
    assert_true lights[1].max <= StackChan::Robot::SoundMotion::BRIGHTEST
  end

  def test_the_same_loudness_draws_nothing_again_until_the_colour_changes
    @sound.sounding = true
    @sound.sound_level = 50
    @motion.tick(0)
    drawn = @display.calls.size
    lit = lights.size
    @motion.tick(100)
    assert_equal [drawn, lit], [@display.calls.size, lights.size]
    @motion.tick(StackChan::Robot::SoundMotion::COLOUR_MS)
    assert_equal drawn, @display.calls.size
    assert_equal lit + 1, lights.size
    assert_not_equal lights[-2], lights[-1]
  end

  def test_the_face_and_the_lights_come_back_when_the_sound_ends
    @sound.sounding = true
    @sound.sound_level = 80
    @motion.tick(0)
    @display.calls.clear
    @sound.sounding = false
    assert_false @motion.tick(100)
    want = FakeDisplay.new
    @dispatcher.current_face.redraw(want)
    assert_equal want.calls, @display.calls
    assert_equal :restore, @led.calls.last.first
    @display.calls.clear
    @motion.tick(200)
    assert_equal [], @display.calls
  end

  def test_the_loudest_sound_opens_the_mouth_all_the_way_on_a_cleared_band
    face = StackChan::Robot::Face
    @sound.sounding = true
    @sound.sound_level = 100
    @motion.tick(0)
    band, mouth = @display.calls.select { |c| c.first == :draw_rect }.map(&:last)
    assert_equal [face::MOUTH_BAND_X, face::MOUTH_BAND_Y, face::MOUTH_BAND_W, face::MOUTH_BAND_H, face::BACKGROUND_COLOR], band[0, 5]
    half_w = face::SPEAKING_MOUTH_HALF_W
    half_h = face::SURPRISED_MOUTH_HALF_H
    assert_equal [face::MOUTH_CX - half_w, face::MOUTH_CY - half_h, half_w * 2, half_h * 2], mouth[0, 4]
  end

  def test_the_mouth_stays_inside_its_band
    face = StackChan::Robot::Face
    @sound.sounding = true
    @sound.sound_level = 100
    @motion.tick(0)
    call = @display.calls.select { |c| c.first == :draw_rect && c.last[4] == face::MOUTH_COLOR }.last.last
    assert_true call[1] >= face::MOUTH_BAND_Y
    assert_true call[1] + call[3] <= face::MOUTH_BAND_Y + face::MOUTH_BAND_H
  end

  def test_the_colours_follow_each_other_every_600_ms
    @sound.sounding = true
    @sound.sound_level = 100
    [0, 599, 600, 1200, 1800, 2400, 3000, 3600].each { |now| @motion.tick(now) }
    assert_equal [[60, 0, 0], [60, 60, 0], [0, 60, 0], [0, 60, 60], [0, 0, 60], [60, 0, 60], [60, 0, 0]], lights
  end

  def test_the_loudness_has_five_steps
    @sound.sounding = true
    [9, 10, 29, 30, 50, 70, 90].each do |level|
      @sound.sound_level = level
      @motion.tick(0)
    end
    assert_equal [0, 12, 24, 36, 48, 60], lights.map(&:first)
  end
end
