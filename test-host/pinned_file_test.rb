require 'test/unit'
require 'tmpdir'
require 'digest'
require_relative '../mrbgems/picoruby-stackchan-sound/aec/lib/pinned_file'

class PinnedFileTest < Test::Unit::TestCase
  def setup
    @dir = Dir.mktmpdir
    @source = File.join(@dir, 'libthing.a')
    File.binwrite(@source, 'object code')
    @into = File.join(@dir, 'cache')
  end

  def teardown
    FileUtils.rm_rf(@dir)
  end

  def fetch(sha256)
    PinnedFile.fetch("file://#{@source}", sha256, @into)
  end

  def test_the_pinned_bytes_are_kept_under_their_own_name
    path = fetch(Digest::SHA256.hexdigest('object code'))
    assert_equal 'libthing.a', File.basename(path)
    assert_equal 'object code', File.binread(path)
  end

  def test_other_bytes_stop_the_build_and_leave_nothing_behind
    error = assert_raise(PinnedFile::Error) { fetch('0' * 64) }
    assert_match(/libthing\.a/, error.message)
    assert_equal [], Dir.glob(File.join(@into, '**', '*')).select { |f| File.file?(f) }
  end

  def test_a_file_fetched_before_is_checked_again
    sha256 = Digest::SHA256.hexdigest('object code')
    path = fetch(sha256)
    File.binwrite(path, 'changed')
    assert_equal 'object code', File.binread(fetch(sha256))
  end

  def test_an_address_that_answers_nothing_stops_the_build
    File.delete(@source)
    assert_raise(PinnedFile::Error) { fetch('0' * 64) }
  end
end
