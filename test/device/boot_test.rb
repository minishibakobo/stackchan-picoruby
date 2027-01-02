BOOT_LOG = []

module Machine
  def self.delay_ms(ms)
    BOOT_LOG << [:delay, ms]
    @offset_us += ms * 1_000
  end
end

class StackChan::Robot::Boot
  def self.puts(line)
    BOOT_LOG << [:puts, line]
  end
end

class I2C
  class << self
    attr_accessor :silent, :version
  end

  def self.new(unit:, frequency:, sda_pin:, scl_pin:)
    BOOT_LOG << [:i2c, unit, frequency, sda_pin, scl_pin]
    Bus.new(silent)
  end

  class Bus
    def initialize(silent)
      @silent = silent
    end

    def write(addr, *data)
      raise IOError, "no answer" if addr == @silent
      BOOT_LOG << [:write, addr, *data]
    end

    def read(addr, len, *params, timeout: nil)
      BOOT_LOG << [:read, addr, len, params, timeout]
      I2C.version
    end
  end
end

class SPI
  def initialize(**options)
    BOOT_LOG << [:spi, options]
  end
end

class GPIO
  OUT = 2

  def initialize(pin, flags)
    @wired = [pin, flags]
  end

  attr_reader :wired
end

module ILI9342
  def self.new(spi:, dc_pin:, cs_pin:, rst_pin:, bl_pin:, **options)
    BOOT_LOG << [:display, spi.class, [dc_pin, cs_pin, rst_pin, bl_pin].map { |pin| pin.wired }, options]
    FakeDisplay.new
  end
end

class PY32IOExpander
  class << self
    attr_accessor :led_failures
  end

  def self.new(i2c)
    Chip.new(i2c)
  end

  class Chip
    def initialize(i2c)
      BOOT_LOG << [:py32, i2c.class]
    end

    def set_direction(pin, out) = BOOT_LOG << [:set_direction, pin, out]
    def set_pull_mode(pin, on) = BOOT_LOG << [:set_pull_mode, pin, on]
    def set_drive_mode(pin, on) = nil
    def digital_write(pin, on) = BOOT_LOG << [:digital_write, pin, on]
    def write_led_ram(_pixels) = nil
    def refresh_leds = BOOT_LOG << [:refresh_leds]

    def set_led_count(_count)
      return if PY32IOExpander.led_failures == 0
      PY32IOExpander.led_failures -= 1
      raise IOError, "the leds did not answer"
    end
  end
end

class UART
  class << self
    attr_accessor :port
  end

  def self.new(**options)
    BOOT_LOG << [:uart, options]
    raise IOError, "no uart" unless port
    port
  end
end

class BootTest < Picotest::Test
  POWER = [
    [:puts, ""],
    [:puts, "[application] boot"],
    [:i2c, :ESP32_I2C0, 100_000, 12, 11],
    [:write, 0x34, 0x97, 0x1C],
    [:write, 0x34, 0x69, 0x35],
    [:write, 0x34, 0x30, 0x3F],
    [:write, 0x34, 0x90, 0xBF],
    [:write, 0x34, 0x92, 13],
    [:write, 0x34, 0x94, 28],
    [:write, 0x34, 0x95, 28],
    [:write, 0x34, 0x27, 0x00],
    [:write, 0x34, 0x99, 24],
    [:write, 0x58, 0x02, 0b00000111],
    [:write, 0x58, 0x03, 0b10000001],
    [:write, 0x58, 0x04, 0b00011000],
    [:write, 0x58, 0x05, 0b00001100],
    [:write, 0x58, 0x11, 0b00010000],
    [:write, 0x58, 0x12, 0b11111111],
    [:write, 0x58, 0x13, 0b11111111],
    [:delay, 20],
    [:write, 0x58, 0x03, 0b10000011],
    [:delay, 10],
  ]

  DISPLAY = [
    [:spi, { unit: :ESP32_SPI3_HOST, frequency: 40_000_000, sck_pin: 36, copi_pin: 37, mode: 2 }],
    [:display, SPI, [[35, 2], [3, 2], [1, 2], [2, 2]],
     { width: 320, height: 240, rotation: :landscape }],
  ]

  LEDS_ON = [
    [:delay, 800],
    [:read, 0x6F, 1, [0x02], 200],
    [:puts, "[application] PY32 REG_VERSION = 0x0A"],
    [:puts, "[boot] step:py32-init-begin"],
    [:py32, I2C::Bus],
    [:puts, "[boot] step:py32-instance"],
    [:set_direction, 0, true],
    [:set_pull_mode, 0, true],
    [:digital_write, 0, true],
    [:delay, 200],
    [:puts, "[boot] step:py32-gpio-enabled"],
    [:set_direction, 13, true],
    [:set_pull_mode, 13, true],
    [:refresh_leds],
    [:puts, "[boot] step:led-init-ok"],
    [:delay, 50],
    [:refresh_leds],
    [:puts, "[boot] step:led-show-ok"],
    [:puts, "[application] LCD cold-boot done (torque-OFF idle)"],
  ]

  SERVO_PORT = [:uart, { unit: :ESP32_UART1, txd_pin: 6, rxd_pin: 7, baudrate: 1_000_000 }]

  def setup
    StackchanEar.reset
    I2C.silent = nil
    I2C.version = "\x0A"
    PY32IOExpander.led_failures = 0
    UART.port = FakeUART.new
    UART.port.read_queue = [1, 2, 1, 2].map { |id| { bytes: [0xFF, 0xFF, id, 2, 0, 0xFD - id] } }
    BOOT_LOG.clear
  end

  def boot
    StackChan::Robot::Boot.run
  end

  def said
    BOOT_LOG.select { |entry| entry[0] == :puts }.map(&:last)
  end

  def writes_of
    i2c = FakeI2C.new
    yield i2c
    i2c.writes.map { |addr, data| [:write, addr, *data] }
  end

  def test_the_power_the_display_the_leds_and_the_devices_come_up_in_this_order
    boot
    touch = writes_of { |i2c| Si12T.new(i2c) }
    amp = writes_of { |i2c| AW88298.new(i2c: i2c).init_amp(48_000) }
    assert_equal POWER, BOOT_LOG[0, POWER.size]
    assert_equal DISPLAY, BOOT_LOG[POWER.size, DISPLAY.size]
    assert_equal LEDS_ON, BOOT_LOG[POWER.size + DISPLAY.size, LEDS_ON.size]
    assert_equal [
      *touch,
      [:puts, "[boot] step:si12t-init-ok"],
      SERVO_PORT,
      [:puts, "[boot] servo init OK (torque OFF, awaiting <torque:on>)"],
      *amp,
      [:puts, "[boot] speaker init OK (AW88298 @ 0x36 + I2S @ 48000Hz)"],
    ], BOOT_LOG[POWER.size + DISPLAY.size + LEDS_ON.size, BOOT_LOG.size]
    assert_equal [0], StackchanEar.opened
  end

  def test_the_robot_sleeps_with_its_eyes_closed_and_its_servos_loose
    devices = boot
    want = FakeDisplay.new
    StackChan::Robot::Face.new(eyes: :closed, mouth: :none).draw(want)
    assert_equal want.calls, devices[:display].calls
    assert_equal [[0xFF, 0xFF, 1, 4, 3, 0x28, 0, 0xCF], [0xFF, 0xFF, 2, 4, 3, 0x28, 0, 0xCE]], UART.port.writes
  end

  def test_every_device_is_handed_over
    devices = boot
    assert_equal [:display, :led, :head, :touch, :speaker, :screen, :camera, :mic], devices.keys
    assert_equal [FakeDisplay, StackchanLed, StackChan::Robot::Head, Si12T, AW88298, FT6336, I2C::Bus, ES7210],
                 devices.values.map(&:class)
  end

  def test_the_head_turns_servo_1_and_nods_servo_2
    head = boot[:head]
    UART.port.writes.clear
    head.apply(yaw_raw: 482, pitch_raw: 633)
    assert_equal [1, 2], UART.port.writes.map { |bytes| bytes[2] }
    assert_equal [[482 >> 8, 482 & 0xFF], [633 >> 8, 633 & 0xFF]], UART.port.writes.map { |bytes| bytes[6, 2] }
  end

  def test_an_expander_that_gives_no_version_boots_all_the_same
    [nil, ""].each do |answer|
      BOOT_LOG.clear
      I2C.version = answer
      assert_equal StackchanLed, boot[:led].class
      assert_false said.any? { |line| line.include?("REG_VERSION") }
    end
  end

  def test_leds_that_answer_at_the_sixth_try_are_used
    PY32IOExpander.led_failures = 5
    assert_equal StackchanLed, boot[:led].class
    assert_equal 6, BOOT_LOG.select { |entry| entry == [:delay, 200] }.size
    assert_true said.include?("[boot] step:led-init-ok")
  end

  def test_leds_that_fail_six_times_end_the_boot
    PY32IOExpander.led_failures = 6
    raised = nil
    begin
      boot
    rescue => e
      raised = [e.class, e.message]
    end
    assert_equal [IOError, "the leds did not answer"], raised
    assert_equal 0, PY32IOExpander.led_failures
    assert_false said.include?("[boot] step:led-init-ok")
  end

  def test_a_touch_sensor_that_does_not_answer_is_left_out
    I2C.silent = 0x68
    devices = boot
    assert_nil devices[:touch]
    assert_true said.include?("[boot] si12t init failed: IOError: no answer")
    assert_equal [StackChan::Robot::Head, AW88298], [devices[:head].class, devices[:speaker].class]
  end

  def test_servos_without_a_port_are_left_out
    UART.port = nil
    devices = boot
    assert_nil devices[:head]
    assert_true said.include?("[boot] servo init failed: IOError: no uart")
    assert_equal AW88298, devices[:speaker].class
  end

  def test_without_the_sound_port_there_is_no_speaker_and_no_microphone
    StackchanEar.refuse
    devices = boot
    assert_equal [nil, nil], [devices[:speaker], devices[:mic]]
    assert_true said.include?("[boot] speaker init failed: IOError: I2S did not open")
  end

  def test_an_amplifier_that_does_not_answer_is_left_out_and_the_robot_still_hears
    I2C.silent = 0x36
    devices = boot
    assert_nil devices[:speaker]
    assert_equal ES7210, devices[:mic].class
    assert_true said.include?("[boot] speaker init failed: IOError: no answer")
  end
end
