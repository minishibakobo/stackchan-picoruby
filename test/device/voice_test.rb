class VoiceTest < Picotest::Test
  class RateSpeaker
    attr_accessor :rate, :volume_db

    def initialize
      @rate = 8000
      @volume_db = 0
    end
  end

  class DrawnText
    attr_reader :drawn

    def initialize
      @drawn = []
    end

    def handle_to(pairs, _out)
      @drawn << pairs["text"] if pairs.key?("text")
    end
  end

  def setup
    StackchanVoice.reset
    StackchanStream.reset
    @speaker = RateSpeaker.new
    @screen = DrawnText.new
    @remote = StackChan::Robot::Remote.new(@screen, speaker: @speaker, voice: StackChan::Robot::Voice.new(@speaker))
  end

  def test_say_speaks_at_the_voice_rate_and_draws_the_text
    @speaker.rate = 8000
    assert_true @remote.say("今日は良い天気です。")
    assert_equal 24000, @speaker.rate
    assert_equal ["今日は良い天気です。"], StackchanVoice.said
    assert_equal [StackChan::Robot::Voice::LOUDNESS], StackchanVoice.loudness
    assert_equal ["今日は良い天気です。"], @screen.drawn
  end

  def test_say_takes_a_loudness
    @remote.say("いち", 100)
    assert_equal [100], StackchanVoice.loudness
  end

  def test_say_while_speaking_is_refused_and_leaves_the_subtitle
    @remote.say("いち")
    assert_false @remote.say("に")
    assert_equal ["いち"], StackchanVoice.said
    assert_equal ["いち"], @screen.drawn
  end

  def test_a_stream_plays_at_its_own_rate_under_its_subtitle
    @speaker.rate = 24000
    assert_true @remote.stream_open("曲")
    assert_equal 8000, @speaker.rate
    assert_equal ["曲"], @screen.drawn
    assert_equal StackchanStream::RING - 3, @remote.stream_push("abc")
    assert_true @remote.stream_finish
    assert_equal ["abc"], StackchanStream.played
  end

  def test_a_stream_without_a_subtitle_draws_nothing
    @remote.stream_open
    assert_equal [], @screen.drawn
  end

  def test_the_voice_and_a_stream_never_sound_together
    @remote.say("いち")
    assert_false @remote.stream_open("曲")
    assert_equal 24000, @speaker.rate
    StackchanVoice.state = StackchanVoice::DONE
    assert_true @remote.stream_open("曲")
    assert_false @remote.say("に")
    assert_false @remote.stream_open("次")
    assert_equal ["いち", "曲"], @screen.drawn
  end

  def test_sounding_is_true_while_the_voice_or_a_stream_sounds
    assert_false @remote.sounding
    @remote.say("いち")
    assert_true @remote.sounding
    StackchanVoice.state = StackchanVoice::UNREAD
    assert_false @remote.sounding
    @remote.stream_open
    assert_true @remote.sounding
    @remote.stream_finish
    assert_false @remote.sounding
  end

  def test_a_stream_is_stopped_before_its_end
    assert_false @remote.stream_stop
    @remote.stream_open
    @remote.stream_push("abc")
    assert_true @remote.stream_stop
    assert_false @remote.sounding
    assert_true @remote.exposed.include?(:stream_stop)
  end

  def test_voice_and_stream_report_in_one_line
    assert_equal ["<voice:idle,error:>\n"], @remote.voice
    assert_equal ["<stream:idle,late:0>\n"], @remote.stream
  end

  def test_without_a_speaker_nothing_sounds
    front = StackChan::Robot::Remote.new(@screen)
    assert_false front.say("いち")
    assert_false front.stream_open
    assert_false front.sounding
    assert_equal ["?\n"], front.voice
    assert_equal ["?\n"], front.stream
  end

  def test_amp_volume_sets_the_speaker_volume_and_answers_it
    assert_equal(-6, @remote.amp_volume(-6))
    assert_equal(-6, @speaker.volume_db)
    assert_equal(-6, @remote.amp_volume)
  end

  def test_amp_volume_without_a_speaker_is_nil
    assert_nil StackChan::Robot::Remote.new(nil).amp_volume(-6)
  end
end
