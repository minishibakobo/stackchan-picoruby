class BenchPart
  def method_missing(_name, *_given)
    nil
  end

  def respond_to_missing?(_name, _private = false)
    true
  end
end

class StackChan::Robot::Boot
  def self.run(hears: true)
    i2c = I2C.new(unit: :ESP32_I2C0, frequency: 100_000, sda_pin: I2C_SDA_PIN, scl_pin: I2C_SCL_PIN)
    @spi = SPI.new(unit: :ESP32_SPI3_HOST, frequency: 40_000_000, sck_pin: SCK_PIN, copi_pin: MOSI_PIN, mode: 2)
    raise IOError, "I2S did not open" unless StackchanEar.open(MCLK_PIN, BENCH_EAR)
    if BENCH_MIC
      StackchanEar.set("aec", 1)
      raise IOError, "the microphone did not start" unless StackchanEar.start
    end
    { display: BenchPart.new, led: BenchPart.new, head: BenchPart.new, speaker: BenchPart.new, camera: i2c, mic: i2c }
  end
end
