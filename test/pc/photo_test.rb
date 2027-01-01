class PhotoTest < Picotest::Test
  JPEG = FakeRobotCamera::JPEG

  class SeeingVoice
    attr_reader :seen, :asked
    attr_accessor :sight

    def initialize
      @seen = []
      @asked = []
      @sight = "人の顔が1つ見える"
    end

    def see(jpeg)
      @seen << jpeg
      @sight
    end

    def respond(text, _state)
      @asked << text
      "だれかおるね"
    end
  end

  LookApp = StackChan.controller do |c|
    c.action(:look) { |s, _a| "reply=#{s.look}" }
  end

  def setup
    FakeClock.reset(0)
    @radio = FakeRobotRadio.new
    @voice = SeeingVoice.new
    central = StackChan::Controller::Central.new(name_prefix: "StackChan", radio: @radio, log_fn: ->(_line) {})
    @daemon = App.wire(central: central, clock: -> { FakeClock.now }, log: ->(_line) {}, out: ->(_line) {})
    @looking = LookApp.wire(central: central, voice: @voice, clock: -> { FakeClock.now }, log: ->(_line) {}, out: ->(_line) {})
    @eye = @radio.camera
  end

  def test_photo_joins_every_part_and_stops_the_camera
    assert_equal JPEG, @daemon.session.photo
    assert_equal [[:shoot, 60], [:part, 0], [:part, 2048], [:part, 4096], [:stop]], @eye.calls
  end

  def test_photo_leaves_a_camera_that_was_running_alone
    @eye.running = true
    @daemon.session.photo(80)
    assert_equal [:shoot, 80], @eye.calls[0]
    assert_false @eye.calls.include?([:stop])
  end

  def test_a_photo_the_camera_could_not_take_is_an_error_and_the_next_one_starts_anew
    @eye.sizes = [0, -1]
    result = @daemon.act(:photo, ["/tmp/never.jpg"])
    assert_equal :error, result[:status]
    assert_true result[:message].include?("no photo")
    @eye.sizes = [JPEG.bytesize]
    assert_equal JPEG, @daemon.session.photo
  end

  def test_a_photo_that_vanishes_half_way_is_an_error
    @eye.empty_at = 2048
    assert_equal :error, @daemon.act(:photo, ["/tmp/never.jpg"])[:status]
  end

  def test_another_command_fits_between_the_parts
    session = @daemon.session
    daemon = @daemon
    other = nil
    task = nil
    @eye.sizes = [0, 0, 0, JPEG.bytesize]
    task = Task.new { other = daemon.act(:face, ["joy"]) }
    assert_equal JPEG, session.photo
    task.join
    task.close
    assert_equal "OK face=joy", other[:out]
  end

  def test_the_mac_app_writes_the_photo_to_the_path
    path = "#{ENV['TMPDIR']}/stackchan-photo-test.jpg"
    assert_equal({ status: :ok, out: "OK photo=#{path} bytes=#{JPEG.bytesize}", message: nil }, @daemon.act(:photo, [path]))
    assert_equal JPEG.bytesize, File.open(path, "rb") { |f| f.read }.bytesize
    File.delete(path)
  end

  def test_look_talks_about_what_the_photo_shows
    result = @looking.act(:look, [])
    assert_equal "reply=だれかおるね", result[:out]
    assert_equal [JPEG], @voice.seen
    assert_equal ["（自分のカメラで前を見た。人の顔が1つ見える）見えたものについて、ひとこと話して"], @voice.asked
    assert_equal ["だれかおるね"], StackchanVoice.said
  end

  def test_look_waits_for_a_recogniser_that_takes_longer_than_the_robot_waits_for_a_word
    slow = @voice
    daemon = @looking
    slow.define_singleton_method(:see) do |jpeg|
      128.times do
        sleep_ms 250
        daemon.tick
      end
      super(jpeg)
    end
    assert_equal "reply=だれかおるね", @looking.act(:look, [])[:out]
    assert_equal 1, @looking.status[:connects]
  end

  def test_look_with_nothing_to_recognise_says_so_to_the_model
    @voice.sight = nil
    @looking.act(:look, [])
    assert_equal ["（自分のカメラで前を見た。何が写っているかは見分けられなかった）見えたものについて、ひとこと話して"], @voice.asked
  end

  def test_watch_runs_the_camera_for_a_minute_or_the_time_given_or_ends_it
    assert_equal "OK watch=60", @daemon.act(:watch, [])[:out]
    assert_equal "OK watch=120", @daemon.act(:watch, ["120"])[:out]
    assert_equal "OK watch=off", @daemon.act(:watch, ["off"])[:out]
    assert_equal [[:start, 60], [:start, 120], [:stop]], @eye.calls
  end

  def failure
    yield
    nil
  rescue StackChan::Controller::Error => e
    [e.class, e.message]
  end

  def test_a_photo_that_does_not_end_is_given_up_after_ten_seconds
    @eye.sizes = [0]
    FakeClock.sleeps.clear
    assert_equal [StackChan::Controller::TimeoutError, "the photo did not end"], failure { @daemon.session.photo }
    assert_equal 50, FakeClock.sleeps.select { |ms| ms == 200 }.size
  end

  def test_a_photo_that_failed_says_how_the_camera_is
    @eye.sizes = [-1]
    assert_equal [StackChan::Controller::DeviceError, "no photo: <camera:off,error:none>"], failure { @daemon.session.photo }
  end

  def test_a_photo_of_one_byte_is_a_photo
    @eye.sizes = [1]
    @eye.jpeg = "j"
    assert_equal "j", @daemon.session.photo
  end
end
