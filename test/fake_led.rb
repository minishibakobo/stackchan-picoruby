class FakeLed
  attr_reader :calls
  attr_accessor :broken

  def initialize
    @calls = []
  end

  def animate_side(side, r, g, b, mode)
    @calls << [:animate_side, [side, r, g, b, mode]]
    self
  end

  def flash_side(side, r, g, b, duration_ms = 300)
    @calls << [:flash_side, [side, r, g, b, duration_ms]]
    self
  end

  def glow(r, g, b)
    @calls << [:glow, [r, g, b]]
    self
  end

  def lamp(index, rgb)
    raise IOError, "I2C write failed" if @broken
    @calls << [:lamp, [index, rgb]]
    self
  end

  def restore
    @calls << [:restore, []]
    self
  end

  def tick(now_ms)
    @calls << [:tick, [now_ms]]
  end

  def show
    @calls << [:show, []]
    self
  end
end
