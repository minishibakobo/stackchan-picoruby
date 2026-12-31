require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'logic_library'
require_relative '../mrbgems/picoruby-stackchan_logic/kernel/live'

class LiveTest < Test::Unit::TestCase
  GEMS = File.join(LogicLibrary::ROOT, 'mrbgems')
  SOUND = 1
  PICTURE = 2
  Got = Struct.new(:link, :kind, :number, :time, :at, :size) do
    def age = at - time
  end

  class << self
    attr_reader :bin

    def startup
      @dir = Dir.mktmpdir
      @bin = File.join(@dir, 'live')
      sources = %w[picoruby-stackchan-camera/src/stackchan_camera.c picoruby-stackchan-live/src/stackchan_live.c
                   picoruby-stackchan-live/src/live_door.c picoruby-moqt/src/moqt.c picoruby-sdu-streams/src/sdu_streams.c]
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-o', @bin,
                                    File.join(LogicLibrary::ROOT, 'test-host/fixtures/live_player.c'), *sources.map { |f| File.join(GEMS, f) }, *LogicLibrary.cc_args)
      raise out unless status.success?
    end

    def shutdown = FileUtils.rm_rf(@dir)
  end

  def play(*scene)
    out, @shown, status = Open3.capture3({ 'ASAN_OPTIONS' => 'detect_leaks=0' }, self.class.bin, *scene, binmode: true)
    assert status.success?, "#{status}\n#{out.lines.last(5).join}\n#{@shown}"
    @got = out.scan(/^got link=(\d+) kind=(\d+) number=(\d+) time=(\d+) at=(\d+) size=(\d+)$/).map { |fields| Got.new(*fields.map(&:to_i)) }
    @out = out.lines(chomp: true)
    @said = out.scan(/^(\w+) now=\d+ (.*)$/).to_h { |label, rest| [label, rest.split(/[ ,]/).to_h { |pair| [*pair.split(/[=:]/, 2), nil].first(2) }] }
  end

  def told(label) = @out.grep(/^#{label} now=/).map { |line| line.split(' ', 3)[2] }
  def of(kind) = @got.select { |chunk| chunk.kind == kind }

  def light(x, y, frame) = (x / 160 * 20 + y / 24 * 7 + frame) % 200 + (x.odd? ? 4 : 0) + (y.odd? ? 8 : 0)
  def colour(x, y) = x.odd? ? 90 + y / 24 : 160 - x / 160 * 9

  def halved(frame)
    (0...120).flat_map do |row|
      (0...80).flat_map do |pair|
        x = pair * 4
        y = row * 2
        mean = ->(columns, &value) { columns.product([y, y + 1]).sum { |column, line| value.(column, line) } / 4 }
        [mean.([x, x + 1]) { |a, b| light(a, b, frame) }, mean.([x, x + 2]) { |a, b| colour(a, b) },
         mean.([x + 2, x + 3]) { |a, b| light(a, b, frame) }, mean.([x + 1, x + 3]) { |a, b| colour(a, b) }]
      end
    end
  end

  def test_the_robot_says_what_it_has_and_sends_it_only_to_who_agrees
    play('start=100', 'link', 'run=1000', 'say=end')
    assert_equal ['by=picoruby-moqt'], told('setup')
    assert_equal ['link=1,track=1,name=sound,request=1,stream=1,timescale=1000,priority=0,order=1,largest=-1',
                  'link=1,track=2,name=camera,request=3,stream=5,timescale=1000,priority=128,order=2,largest=-1'], told('publish')
    assert_operator of(PICTURE).size, :>=, 5
    assert @said['end'].key?('sending')
    { 'none' => 'asking', 'mute' => 'asking', 'no' => 'refused' }.each do |answer, state|
      play("answer=#{answer}", 'start=100', 'link', 'sound=32', 'run=1000', 'say=end')
      assert_equal 2, told('publish').size
      assert_empty @got
      assert_equal %w[0 0], @said['end'].values_at('pictures', 'sounds')
      assert @said['end'].key?(state), answer
    end
  end

  def test_the_second_viewer_hears_where_the_pictures_have_got_to
    play('start=100', 'link', 'run=1000', 'stop', 'run=300', 'start=100', 'link', 'run=1000')
    before = of(PICTURE).select { |picture| picture.link == 1 }.map(&:number).max
    assert_operator told('publish').last[/largest=(\d+)/, 1].to_i, :>=, before
    assert_operator of(PICTURE).find { |picture| picture.link == 2 }.number, :>, before
  end

  def test_the_picture_that_arrives_is_the_camera_s_at_half_the_width_and_height
    play('dump=1', 'start=100', 'run=300', 'link', 'run=1000')
    assert_equal halved(of(PICTURE).first.time / 100 + 1), @shown.bytes
  end

  def test_nothing_is_made_or_sent_before_someone_is_connected
    play('start=100', 'run=1000', 'say=alone')
    assert_empty @got
    assert_equal %w[0 0], @said['alone'].values_at('pictures', 'bytes')
    assert @said['alone'].key?('waiting')
  end

  def test_a_line_that_is_fast_enough_carries_every_picture_in_order
    play('start=100', 'link', 'rate=60000', 'run=3000', 'say=end')
    assert_equal (0...of(PICTURE).size).to_a, of(PICTURE).map(&:number)
    assert_operator of(PICTURE).size, :>=, 28
    assert_equal '0', @said['end']['dropped']
    assert_operator of(PICTURE).map(&:age).max, :<=, 60
  end

  def test_a_slow_line_drops_the_old_pictures_and_what_arrives_stays_new
    play('start=100', 'link', 'rate=6000', 'jpeg=4000', 'run=20000', 'say=end')
    numbers = of(PICTURE).map(&:number)
    assert_equal numbers.sort.uniq, numbers
    assert_operator numbers.each_cons(2).count { |a, b| b > a + 1 }, :>, numbers.size / 2
    assert_in_delta 6000 * 20 / 4020, numbers.size, 2
    ages = of(PICTURE).map(&:age)
    assert_operator ages.max, :<=, (4020 + 4 * 251 + 480) * 1000 / 6000 + 110
    assert_in_delta ages[2], ages.last, 150
    made, sent, dropped = @said['end'].values_at('pictures', 'sent', 'dropped').map(&:to_i)
    assert_include 0..2, made - sent - dropped
  end

  def test_sound_passes_a_picture_that_is_on_its_way
    play('start=100', 'link', 'sound=32', 'rate=12000', 'jpeg=8000', 'run=10000', 'say=end')
    assert_equal (0...of(SOUND).size).to_a, of(SOUND).map(&:number)
    assert_operator of(SOUND).size, :>=, 150
    assert_operator of(SOUND).map(&:age).max, :<=, (4 * 251 + 153) * 1000 / 12_000 + 20
    assert_operator of(PICTURE).size, :>=, 8
    assert_equal '0', @said['end']['sounds_dropped']
  end

  def test_a_line_too_slow_for_the_sound_drops_the_oldest_sound_and_sends_no_picture
    play('start=100', 'link', 'sound=32', 'rate=2000', 'run=20000', 'say=end')
    assert_empty of(PICTURE)
    numbers = of(SOUND).map(&:number)
    assert_equal numbers.sort.uniq, numbers
    assert_operator @said['end']['sounds_dropped'].to_i, :>, 100
    assert_operator of(SOUND).last.age, :<=, 5000
  end

  def test_a_link_lost_inside_a_picture_leaves_the_next_one_with_whole_pictures
    play('start=100', 'link', 'cut=13', 'run=1000', 'say=lost', 'link', 'run=1000', 'say=back')
    assert_equal [1, 2], of(PICTURE).map(&:link).uniq
    assert_equal '1', @said['lost']['links']
    assert @said['lost'].key?('waiting')
    assert_operator of(PICTURE).count { |chunk| chunk.link == 2 }, :>=, 5
    assert_operator of(PICTURE).find { |chunk| chunk.link == 2 }.age, :<=, 400
  end

  def test_a_picture_too_large_for_its_shelf_is_counted_and_not_sent
    play('start=100', 'link', 'jpeg=16369', 'run=1000', 'say=large', 'jpeg=16368', 'rate=60000', 'run=1000', 'say=fits')
    assert_operator @said['large']['failed'].to_i, :>=, 9
    assert_equal '0', @said['large']['pictures']
    assert_equal [16_368], of(PICTURE).map(&:size).uniq
  end

  def test_a_stop_says_so_ends_the_link_and_wipes_every_picture
    play('start=100', 'link', 'run=1000', 'say=on', 'stop', 'run=300', 'say=off', 'start=100', 'link', 'run=1000', 'say=again')
    assert_not_equal '0', @said['on']['left']
    assert_equal %w[1 0], @said['off'].values_at('closed', 'left')
    assert @said['off'].key?('off')
    assert_operator of(PICTURE).count { |chunk| chunk.link == 2 }, :>=, 5
    assert_equal ['stream=1,status=2,streams=0'], told('done').grep(/^stream=1/).map { |line| line[/.*(?=,begun)/] }
    streams, begun = told('done').grep(/^stream=5,status=2/).first.scan(/streams=(\d+),begun=(\d+)/).first
    assert_equal streams, begun
    assert_equal ['code=0'], told('close')
  end

  def test_a_picture_cut_by_a_stop_is_reset
    play('start=100', 'link', 'jpeg=12000', 'rate=8000', 'run=1000', 'stop', 'run=900', 'say=off')
    assert_equal ['stream=7,code=1,current=1'], told('reset')
    assert_equal 1, told('done').grep(/^stream=5,status=2,streams=1,begun=1,why=$/).size
    assert_equal %w[1 0], @said['off'].values_at('closed', 'left')
  end

  def test_a_line_that_stands_still_is_closed_a_second_after_the_stop
    play('start=100', 'link', 'jpeg=12000', 'run=300', 'rate=1', 'run=500', 'stop', 'run=500', 'say=soon', 'run=1000', 'say=late')
    assert_equal %w[0 1], [@said['soon']['closed'], @said['late']['closed']]
  end

  def test_a_microphone_that_is_taken_ends_the_sound_with_the_reason_and_not_the_picture
    { 1 => ['the microphone is in use', 'busy'], 2 => ['the microphone did not start', 'broken'] }.each do |reason, (why, state)|
      play('start=100', 'link', 'run=300', "refuse=#{reason}", 'sound=32', 'run=1000', 'say=end')
      assert_equal ["stream=1,status=0,streams=0,begun=#{told('done').first[/begun=(\d+)/, 1]},why=#{why}"], told('done')
      assert_empty of(SOUND)
      assert_operator of(PICTURE).size, :>=, 5
      assert_equal state, @said['end']['sound']
    end
  end

  def logic
    StackchanLiveLogic.new.tap do |live|
      live.open(40)
      live.linked(1)
      live.hear_setup
      [SOUND, PICTURE].each { |kind| live.answer(kind, true) }
      3.times { live.turn(475); live.sent }
    end
  end

  def test_a_sound_waits_for_room_for_all_of_it_and_is_never_cut
    live = logic
    live.fill(PICTURE, live.slot(PICTURE), 0, 1000)
    live.fill(SOUND, live.slot(SOUND), 20, 320)
    assert_equal [0, 0], [live.turn(299), live.turn(1)]
    assert live.waiting?
    assert_equal [SOUND, 300], [live.turn(300), live.count]
    live.sent
    assert_equal [PICTURE, 299], [live.turn(299), live.count]
  end

  def test_a_sound_larger_than_a_packet_is_not_kept
    live = logic
    assert live.fill(SOUND, live.slot(SOUND), 20, 496)
    assert_equal 0, live.turn(475)
    assert_match(/failed:1,/, live.report)
    live.fill(SOUND, live.slot(SOUND), 20, 495)
    assert_equal [SOUND, 475], [live.turn(475), live.count]
  end

  def test_a_viewer_can_leave_one_track
    play('start=100', 'link', 'sound=32', 'jpeg=8000', 'run=1000', 'tell=4,5', 'run=300', 'say=left', 'run=2000', 'say=end')
    assert_operator of(PICTURE).size, :>, 0
    assert_equal @said['left']['pictures'], @said['end']['pictures']
    assert_operator of(SOUND).last.time, :>, 3000
    assert @said['end'].key?('refused')
  end

  def test_a_viewer_that_breaks_the_rules_is_told_the_code_and_let_go
    { 'tell=2,2' => 0x306, 'tell=1,0' => 0x303, 'tell=9,0' => 0x200 }.each do |telling, code|
      play('start=100', 'link', 'run=1000', telling, 'run=300', 'say=end')
      assert_equal ["code=#{code}"], told('close'), telling
      assert_equal '1', @said['end']['closed']
      assert @said['end'].key?('waiting')
    end
    play('answer=bad', 'start=100', 'link', 'run=1000')
    assert_equal ["code=#{0x303}"], told('close')
  end

  def test_the_door_opens_only_to_a_link_whose_number_was_entered
    play('knock=67', 'start=100', 'knock=0', 'knock=65', 'knock=31', 'knock=67', 'stop', 'knock=67', 'link', 'run=100')
    assert_equal %w[0 1 1 1 2 0], @out.grep(/^\d$/)
    assert_equal 1, @out.grep(/^refused/).size
  end

  def test_a_number_is_new_each_time_shown_until_answered_and_asked_three_times_at_most
    play('start=100', 'ask=4000123', 'answered', 'number', 'ask=999999', 'ask=5', 'knock=0', 'answered', 'ask=6', 'number',
         'stop', 'number', 'start=100', 'knock=0', 'ask=7', 'stop', 'number', 'ask=8')
    assert_equal ['made=123 shown=123 asked=1', '-1', 'made=999999 shown=999999 asked=2', 'made=5 shown=5 asked=3', '0', 'made=6 shown=-1 asked=3', '-1',
                  '-1', '1', 'made=7 shown=7 asked=1', '-1', 'made=8 shown=-1 asked=1'], @out.grep(/^(made|-?\d+$)/)
  end
end
