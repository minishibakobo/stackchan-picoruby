class StackchanBarge
  NOTHING = 0
  DUCK    = 1
  RELEASE = 2
  CUT     = 3

  QUIETEST    = 20
  DUCK_WINDOW = 5
  DUCK_VOTES  = 4
  CUT_WINDOW  = 14
  CUT_VOTES   = 10

  attr_reader :noise, :speech
  attr_accessor :over_noise, :over_echo, :leak

  def initialize
    @over_noise = 400
    @over_echo = 200
    @leak = 100
    @noise = QUIETEST
    @echo = 0
    @votes = 0
    @ducked = false
    @speech = false
  end

  def reset
    @noise = QUIETEST
    @echo = 0
    @votes = 0
    @ducked = false
    @speech = false
  end

  def feed(cleaned, reference, sounding)
    @echo = @echo * 3 / 4
    @echo = reference if reference > @echo
    left = @echo * @leak / 1000
    @speech = cleaned * 100 > @noise * @over_noise && cleaned * 100 > left * @over_echo
    follow_noise(cleaned) if !@speech || !sounding
    @votes = ((@votes << 1) | (@speech ? 1 : 0)) & ((1 << CUT_WINDOW) - 1)
    return silent unless sounding
    if votes(CUT_WINDOW) >= CUT_VOTES
      @votes = 0
      @ducked = false
      CUT
    elsif !@ducked && votes(DUCK_WINDOW) >= DUCK_VOTES
      @ducked = true
      DUCK
    elsif @ducked && votes(DUCK_WINDOW) == 0
      @ducked = false
      RELEASE
    else
      NOTHING
    end
  end

  private

  def silent
    was = @ducked
    @votes = 0
    @ducked = false
    was ? RELEASE : NOTHING
  end

  def votes(window)
    bits = @votes & ((1 << window) - 1)
    count = 0
    while bits != 0
      count += bits & 1
      bits >>= 1
    end
    count
  end

  def follow_noise(cleaned)
    if cleaned < @noise
      @noise -= (@noise - cleaned + 3) / 4
    else
      @noise += @noise / 64 + 1
    end
    @noise = QUIETEST if @noise < QUIETEST
  end
end
