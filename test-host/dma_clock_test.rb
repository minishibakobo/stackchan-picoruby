require 'test/unit'
require 'open3'
require 'tmpdir'

class DmaClockTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)

  def elapsed(blocks, jitter: 0)
    Dir.mktmpdir do |dir|
      bin = File.join(dir, 'clock')
      out, status = Open3.capture2e('cc', '-std=gnu11', '-Wall', '-Wextra', '-Werror', '-o', bin, File.join(ROOT, 'test-host/fixtures/dma_clock.c'))
      raise out unless status.success?
      lines = blocks.each_with_index.map { |n, i| "#{n} #{1_000_000 + n * 5000 + (i.odd? ? jitter : 0)}\n" }
      out, = Open3.capture2(bin, stdin_data: lines.join)
      return out.split.map(&:to_i)
    end
  end

  def test_blocks_in_a_row_are_one_apart
    assert_equal [1] * 40, elapsed((0...40).to_a, jitter: 2300)
  end

  def test_missed_blocks_are_counted_from_the_buffer_that_came
    (1..5).each do |missed|
      seen = (0...12).to_a + [12 + missed, 13 + missed]
      assert_equal [1] * 12 + [missed + 1, 1], elapsed(seen, jitter: 2300)
    end
  end

  def test_a_block_missed_while_the_buffers_are_learnt_is_counted_and_forgotten_after
    (1..5).each do |first|
      [1, 2, 7].each do |missed|
        seen = (0...first).to_a + (first + missed...first + missed + 60).to_a
        assert_equal [1] * first + [missed + 1] + [1] * 59, elapsed(seen), "#{missed} missed after #{first}"
      end
    end
  end

  def test_a_gap_longer_than_the_six_buffers_is_counted_with_the_time
    [6, 11, 17, 40, 200].each do |missed|
      assert_equal missed + 1, elapsed((0...12).to_a + [12 + missed]).last
    end
  end
end
