require 'test/unit'
require 'fileutils'
require 'open3'
require 'tmpdir'
require_relative 'logic_library'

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
      sources = %w[picoruby-stackchan-camera/src/stackchan_camera.c picoruby-stackchan-live/src/stackchan_live.c picoruby-live-chunk/src/live_chunk.c]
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
    @said = out.scan(/^(\w+) now=\d+ (.*)$/).to_h { |label, rest| [label, rest.split(/[ ,]/).to_h { |pair| [*pair.split(/[=:]/, 2), nil].first(2) }] }
  end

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
    assert_operator ages.max, :<=, (4020 + 3000 + 480) * 1000 / 6000 + 110
    assert_in_delta ages[2], ages.last, 150
    made, sent, dropped = @said['end'].values_at('pictures', 'sent', 'dropped').map(&:to_i)
    assert_include 0..2, made - sent - dropped
  end

  def test_sound_passes_a_picture_that_is_on_its_way
    play('start=100', 'link', 'sound=64', 'rate=12000', 'jpeg=8000', 'run=10000', 'say=end')
    assert_equal (0...of(SOUND).size).to_a, of(SOUND).map(&:number)
    assert_operator of(SOUND).size, :>=, 150
    assert_operator of(SOUND).map(&:age).max, :<=, (3000 + 480 + 272) * 1000 / 12_000 + 20
    assert_operator of(PICTURE).size, :>=, 8
    assert_equal '0', @said['end']['sounds_dropped']
  end

  def test_a_line_too_slow_for_the_sound_drops_the_oldest_sound_and_sends_no_picture
    play('start=100', 'link', 'sound=64', 'rate=2000', 'run=20000', 'say=end')
    assert_empty of(PICTURE)
    numbers = of(SOUND).map(&:number)
    assert_equal numbers.sort.uniq, numbers
    assert_operator @said['end']['sounds_dropped'].to_i, :>, 100
    assert_operator of(SOUND).last.age, :<=, 5000
  end

  def test_a_link_lost_inside_a_picture_leaves_the_next_one_with_whole_pictures
    play('start=100', 'link', 'cut=8', 'run=1000', 'say=lost', 'link', 'run=1000', 'say=back')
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

  def test_a_stop_ends_the_link_and_wipes_every_picture
    play('start=100', 'link', 'run=1000', 'say=on', 'stop', 'run=300', 'say=off', 'start=100', 'link', 'run=1000', 'say=again')
    assert_not_equal '0', @said['on']['left']
    assert_equal %w[1 0], @said['off'].values_at('closed', 'left')
    assert @said['off'].key?('off')
    assert_operator of(PICTURE).count { |chunk| chunk.link == 2 }, :>=, 5
  end
end
