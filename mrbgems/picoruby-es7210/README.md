# picoruby-es7210

ES7210 microphone ADC (I2C 0x40), set up for two microphones as standard stereo I2S with an
MCLK of 256 times the sample rate.

## Usage

```ruby
mic = ES7210.new(i2c)
mic.chip_id
mic.start
mic.gain = 0x1B
mic.stop
```

MCLK has to run before `start`. `chip_id` is 0x7210. `gain=` takes the register value of
MIC1 and MIC2 (0x10 turns the amplifier on, the lower four bits are 3 dB steps). Every method
raises what `I2C#read` and `I2C#write` raise.
