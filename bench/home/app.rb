class BenchPart
  def method_missing(_name, *_given)
    nil
  end

  def respond_to_missing?(_name, _private = false)
    true
  end
end

class BenchScreen
  def poll
    ready = StackchanCall.ready?
    return if ready == (@ready || false)
    @ready = ready
    [160, 120]
  end
end

class StackChan::Robot::Boot
  def self.run
    i2c = I2C.new(unit: :ESP32_I2C0, frequency: 100_000, sda_pin: I2C_SDA_PIN, scl_pin: I2C_SCL_PIN)
    @spi = SPI.new(unit: :ESP32_SPI3_HOST, frequency: 40_000_000, sck_pin: SCK_PIN, copi_pin: MOSI_PIN, mode: 2)
    raise IOError, "I2S did not open" unless StackchanEar.open(MCLK_PIN)
    { display: BenchPart.new, led: BenchPart.new, head: BenchPart.new, speaker: BenchPart.new, screen: BenchScreen.new, camera: i2c, mic: BenchPart.new }
  end
end
