# picoruby-aw88298

AW88298 class-D amplifier over I2C (0x36): its registers and volume. The sound itself
goes over I2S from `picoruby-stackchan-sound`.

## Usage

```ruby
amp = AW88298.new(i2c: i2c, volume_db: -3)
amp.init_amp(48_000)
amp.volume_db = -6
```

`volume_db` is the amplifier volume in dB, from 0 (full, the default) to -96.
The register takes 0.5 dB steps; a value between steps goes to the louder one.
Setting it writes the register at once, also while sound plays. A value outside
the range raises `ArgumentError`.
