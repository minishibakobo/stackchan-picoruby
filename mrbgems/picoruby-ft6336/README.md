# picoruby-ft6336

FT6336 capacitive touch panel (I2C 0x38).

## Usage

```ruby
panel = FT6336.new(i2c)
panel.read
panel.poll
```

`read` returns `[x, y]` of the first finger, or nil when nothing touches the panel. `poll`
returns `[x, y]` once when a touch starts and nil while the touch is held and until it is
released. Both raise what `I2C#read` raises.
