class StackchanBarge
  NOTHING = 0
  DUCK    = 1
  RELEASE = 2
  CUT     = 3

  QUIETEST    = 20
  FAINTEST    = 40
  LOUDEST     = 32_768
  FIRST_LEAK  = 4000
  WORST_LEAK  = 20_000
  ALIKE       = 40
  SETTLE      = 12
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
    @leaking = FIRST_LEAK
    @settling = SETTLE
    @cleaned = 0
    @loud = false
    @noise = QUIETEST
    @echo = 0
    @votes = 0
    @ducked = false
    @speech = false
  end

  def reset
    @leaking = FIRST_LEAK
    @settling = SETTLE
    @noise = QUIETEST
    @echo = 0
    @votes = 0
    @ducked = false
    @speech = false
  end

  def hear(cleaned, reference)
    @cleaned = cleaned
    @echo = @echo * 3 / 4
    @echo = reference if reference > @echo
    left = @echo * (@leaking > @leak ? @leaking : @leak) / 1000
    left = LOUDEST if left > LOUDEST
    @loud = cleaned * 100 > @noise * @over_noise
    @loud && cleaned * 100 > left * @over_echo
  end

  def feed(louder, alike, sounding)
    @speech = louder && alike < ALIKE && @settling == 0
    learn_leak if sounding && @echo > FAINTEST
    if @settling > 0
      @settling -= 1
      @noise += (@cleaned - @noise) / 2 unless sounding
      @noise = QUIETEST if @noise < QUIETEST
    elsif !(@loud && sounding)
      follow_noise(@cleaned)
    end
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

  def learn_leak
    now = @cleaned * 1000 / @echo
    now = WORST_LEAK if now > WORST_LEAK
    if now < @leaking
      @leaking -= (@leaking - now + 7) / 8
    elsif @speech
      @leaking += @leaking / 64 + 1
    elsif @cleaned > @noise * 2
      @leaking += (now - @leaking) / 4 + 1
    end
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
