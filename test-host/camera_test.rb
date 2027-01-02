require 'test/unit'
require 'open3'
require 'tmpdir'
require 'fileutils'
require_relative 'logic_library'

class CameraTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  GEM = File.join(ROOT, 'mrbgems/picoruby-stackchan-camera')

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'camera')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-o', @bin,
                                    File.join(ROOT, 'test-host/fixtures/camera_player.c'), File.join(GEM, 'src/stackchan_camera.c'), *LogicLibrary.cc_args)
      raise out unless status.success?
    end

    def shutdown
      FileUtils.rm_rf(@dir)
    end
  end

  def play(scene)
    out, err, status = Open3.capture3({ 'ASAN_OPTIONS' => 'detect_leaks=0' }, self.class.bin, scene, binmode: true)
    assert status.success?, "#{status}\n#{out}"
    [out.lines(chomp: true), err.bytes]
  end

  def line(lines, label)
    lines.find { |l| l.start_with?("#{label} ") } or flunk("no #{label} in #{lines}")
  end

  def jpeg(size) = Array.new(size) { |i| i * 31 % 251 + 1 }

  def test_a_checkerboard_becomes_a_40_by_30_picture_of_its_cell_means
    lines, thumbnail = play('thumbnail')
    wanted = (0...30).flat_map { |y| (0...40).map { |x| ((x + y).odd? ? 200 : 20) + (y == 29 ? 30 : 0) } }
    assert_equal wanted, thumbnail
    assert_equal 'before state=off thumb=0 jpeg=0 left=0', line(lines, 'before')
    assert_match(/\Aon state=on thumb=1 jpeg=0 /, line(lines, 'on'))
    assert_equal 'interval 200', line(lines, 'interval')
    assert_equal 'counts spawns=1 inits=1 deinits=0 takes=1 returns=1', line(lines, 'counts')
    assert_equal 'report on,error:none,init_ms:260,frames:1,dropped:0,frame_ms:40,jpeg_ms:0,jpeg_bytes:0,stack_free:9000,internal_free:120000,internal_least:110000',
                 line(lines, 'report')
  end

  def test_the_photo_read_in_parts_is_the_photo_that_was_encoded
    lines, read = play('photo')
    assert_equal 'least 0 5000', line(lines, 'least')
    assert_equal 'shoot 1 again 0', line(lines, 'shoot')
    assert_match(/\Aasked state=shooting thumb=1 jpeg=0 /, line(lines, 'asked'))
    assert_match(/\Ataken state=on thumb=1 jpeg=5000 /, line(lines, 'taken'))
    assert_equal 'quality 60', line(lines, 'quality')
    assert_equal jpeg(5000), read
    assert_equal 'outside 0 0 0', line(lines, 'outside')
    assert_equal 'tail 3', line(lines, 'tail')
    assert_match(/jpeg_ms:300,jpeg_bytes:5000,/, line(lines, 'report'))
  end

  def test_a_photo_over_64_kb_fails_and_none_of_it_is_kept
    lines, = play('large')
    assert_match(/\Afull state=on thumb=1 jpeg=65536 /, line(lines, 'full'))
    assert_match(/\Aover state=on thumb=1 jpeg=0 left=2400\z/, line(lines, 'over'))
    assert_match(/\Areport on,error:jpeg_too_big,.*jpeg_bytes:65537,/, line(lines, 'report'))
    assert_match(/\Anone state=on thumb=1 jpeg=0 left=2400\z/, line(lines, 'none'))
    assert_match(/\Areport on,error:jpeg,/, lines.last)
  end

  def test_a_stop_during_a_shot_wipes_the_pictures
    lines, = play('stop')
    assert_no_match(/left=0\z/, line(lines, 'taken'))
    assert_match(/\Astopped state=stopping thumb=0 jpeg=0 /, line(lines, 'stopped'))
    assert_equal 'part 0 shoot 0', line(lines, 'part')
    assert_equal 'after state=off thumb=0 jpeg=0 left=0', line(lines, 'after')
    assert_equal 'interval 50', line(lines, 'interval')
    assert_match(/inits=1 deinits=1 /, line(lines, 'counts'))
  end

  def test_starting_twice_gives_one_task_and_one_camera
    lines, = play('twice')
    assert_equal 'start 1 1', line(lines, 'start')
    assert_match(/\Aasked state=starting thumb=0 /, line(lines, 'asked'))
    assert_match(/\Aon state=on thumb=1 /, line(lines, 'on'))
    assert_equal 'interval 500', line(lines, 'interval')
    assert_match(/\Acounts spawns=1 inits=1 deinits=0 takes=4 returns=4\z/, line(lines, 'counts'))
  end

  def test_a_stop_and_a_start_between_two_frames_wipes_and_starts_again
    lines, = play('restart')
    assert_match(/\Astopping state=stopping thumb=0 jpeg=0 /, line(lines, 'stopping'))
    assert_match(/\Arestarted state=starting thumb=0 jpeg=0 /, line(lines, 'restarted'))
    assert_equal 'shoot 1', line(lines, 'shoot')
    assert_match(/\Aagain state=on thumb=1 jpeg=5000 /, line(lines, 'again'))
    assert_equal 'quality 80', line(lines, 'quality')
    assert_equal 'off state=off thumb=0 jpeg=0 left=0', line(lines, 'off')
    assert_match(/\Aback state=on thumb=1 jpeg=0 /, line(lines, 'back'))
    assert_match(/spawns=1 inits=3 deinits=2 /, line(lines, 'counts'))
  end

  def test_a_failed_start_shows_in_state_and_report_and_can_be_tried_again
    lines, = play('failed')
    assert_equal 'failed state=failed thumb=0 jpeg=0 left=0', line(lines, 'failed')
    assert_equal 'shoot 0', line(lines, 'shoot')
    assert_match(/\Areport failed,error:no_sensor,init_ms:260,frames:0,/, line(lines, 'report'))
    assert_equal 'start 1', line(lines, 'start')
    assert_match(/\Aretry state=starting /, line(lines, 'retry'))
    assert_match(/\Aon state=on thumb=1 /, line(lines, 'on'))
    assert_match(/\Areport on,error:none,/, lines.last)
    assert_match(/spawns=1 inits=2 deinits=0 /, line(lines, 'counts'))
  end

  def test_a_frame_that_does_not_come_fails_the_shot_and_is_counted
    lines, = play('dropped')
    assert_match(/\Alost state=on thumb=1 jpeg=0 /, line(lines, 'lost'))
    assert_match(/\Areport on,error:frame,.*frames:1,dropped:1,/, line(lines, 'report'))
    assert_match(/\Afound state=on thumb=1 jpeg=5000 /, line(lines, 'found'))
    assert_match(/\Areport on,error:none,.*frames:2,dropped:2,/, lines.last)
    assert_match(/takes=3 returns=3/, line(lines, 'counts'))
  end

  TASK = 'task camera core=1 priority=1 stack=16384 psram=1'.freeze

  def reports(lines) = lines.grep(/\Areport /).map { |l| l[/\Areport ([^,]*,error:[^,]*),/, 1] }

  def test_no_memory_for_the_photo_is_a_refusal_and_the_next_start_asks_for_what_is_missing
    lines, = play('memory')
    assert_equal ['start 0 kept 1'] * 2, lines.grep(/\Astart /)
    assert_equal ['refused state=off thumb=0 jpeg=0 left=0'] * 2, lines.grep(/\Arefused /)
    assert_equal ['off,error:memory', 'off,error:memory', 'on,error:none'], reports(lines)
    assert_equal 'sizes 2400 65536 of 2', line(lines, 'sizes')
    assert_equal [TASK], lines.grep(/\Atask /)
    assert_match(/\Aon state=on thumb=1 /, line(lines, 'on'))
  end

  def test_no_memory_for_the_thumbnails_is_a_refusal
    lines, = play('thumbs')
    assert_equal 'start 0 kept 1', line(lines, 'start')
    assert_equal ['off,error:memory', 'on,error:none'], reports(lines)
  end

  def test_a_task_that_does_not_start_is_a_refusal
    lines, = play('task')
    assert_equal 'start 0', line(lines, 'start')
    assert_equal 'refused state=off thumb=0 jpeg=0 left=0', line(lines, 'refused')
    assert_equal ['off,error:task', 'on,error:none'], reports(lines)
    assert_equal [TASK] * 2, lines.grep(/\Atask /)
  end

  def test_a_frame_one_byte_short_is_dropped
    lines, = play('short')
    assert_match(/,frames:1,dropped:1,/, line(lines, 'report'))
    assert_match(/,frames:2,dropped:1,/, lines.last)
    assert_match(/takes=3 returns=3/, line(lines, 'counts'))
  end

  def test_a_camera_that_never_came_up_is_not_taken_down
    lines, = play('shut')
    assert_equal 'off state=off thumb=0 jpeg=0 left=0', line(lines, 'off')
    assert_match(/inits=1 deinits=0 takes=0 /, line(lines, 'counts'))
    assert_equal 'interval 50', line(lines, 'interval')
  end

  def test_each_thumbnail_is_the_newest_picture
    _, read = play('turns')
    pictures = read.each_slice(1200).to_a
    assert_equal [3, [100], [101]], [pictures.size, pictures[1].uniq, pictures[2].uniq]
  end

  def test_what_the_logic_raises_is_counted
    lines, = play('raised')
    assert_equal ['raised 1', 'raised 1'], lines.grep(/\Araised /)
  end
end
