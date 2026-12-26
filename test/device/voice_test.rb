class VoiceTest < Picotest::Test
  class RateSpeaker
    attr_accessor :rate
    attr_reader :played

    def initialize
      @rate = 8000
      @played = []
    end

    def play_ulaw(clip)
      @played << clip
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
    StackchanVoice.state = StackchanVoice::IDLE
    StackchanVoice.said.clear
    @speaker = RateSpeaker.new
    @screen = DrawnText.new
    @remote = StackChan::Robot::Remote.new(@screen, speaker: @speaker, voice: StackChan::Robot::Voice.new(@speaker))
  end

  def settle
    i = 0
    while i < 10
      Task.pass
      i += 1
    end
  end

  def send_clip(bytes)
    @remote.audio_begin(bytes.bytesize)
    @remote.audio_chunk(bytes)
    @remote.audio_play
  end

  def test_say_sets_the_speaker_to_the_voice_rate_speaks_and_draws_the_text
    assert_true @remote.say("今日は良い天気です。")
    assert_equal 24000, @speaker.rate
    assert_equal ["今日は良い天気です。"], StackchanVoice.said
    assert_equal ["今日は良い天気です。"], @screen.drawn
  end

  def test_say_while_speaking_is_refused_and_leaves_the_subtitle
    @remote.say("いち")
    assert_false @remote.say("に")
    assert_equal ["いち"], StackchanVoice.said
    assert_equal ["いち"], @screen.drawn
  end

  def test_a_clip_waits_until_the_voice_is_done
    @remote.say("いち")
    send_clip("ab")
    assert_true @remote.perform_audio_play
    settle
    assert_equal [], @speaker.played
    StackchanVoice.state = StackchanVoice::DONE
    @remote.perform_audio_play
    settle
    assert_equal ["ab"], @speaker.played
  end

  def test_say_is_refused_while_a_clip_waits
    send_clip("ab")
    assert_false @remote.say("いち")
    assert_equal [], StackchanVoice.said
    assert_equal 8000, @speaker.rate
  end

  def test_the_link_counts_as_active_while_the_voice_speaks
    assert_false @remote.perform_audio_play
    @remote.say("いち")
    assert_true @remote.perform_audio_play
    StackchanVoice.state = StackchanVoice::UNREAD
    assert_false @remote.perform_audio_play
  end

  def test_voice_reports_in_one_line
    assert_equal ["<voice:state:0>\n"], @remote.voice
  end

  def test_without_a_speaker_nothing_is_said
    front = StackChan::Robot::Remote.new(@screen)
    assert_false front.say("いち")
    assert_equal ["?\n"], front.voice
  end
end
