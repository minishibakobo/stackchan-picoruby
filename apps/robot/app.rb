require 'spi'
require 'gpio'
require 'i2c'
require 'machine'
require 'uart'
require 'ili9342'
require 'py32-io-expander'
require 'stackchan-protocol'
require 'scservo'
require 'ble'
require 'i2s'

StackChan.robot do |bot|
  bot.face :neutral
  bot.face :smile,     mouth: 8
  bot.face :joy,       mouth: 18
  bot.face :surprised, mouth: :open
  bot.face :sad,       mouth: -8
  bot.face :angry,     brows: :angry
  bot.face :closed,    eyes: :closed, mouth: :none

  bot.face_index "0" => :neutral, "1" => :smile, "2" => :joy,
                 "3" => :surprised, "4" => :sad, "5" => :angry

  bot.on_touch(:back)  { |r| r.face(:surprised); r.led(:both,  [0, 60, 0], flash: 300); r.say("わっ、びっくりした。") }
  bot.on_touch(:right) { |r| r.face(:angry);     r.led(:right, [60, 0, 0], flash: 300); r.say("もう、おこるよ。") }
  bot.on_touch(:left)  { |r| r.face(:sad);       r.led(:left,  [0, 0, 60], flash: 300); r.say("そこはさみしいな。") }

  bot.on_tap(x: 80..240, y: 70..130) { |r, _x, _y| r.blink(300) }
  bot.on_tap { |r, _x, _y| r.face(:smile) }

  bot.on_motion { |r, x, _amount| r.turn(x * 30 / 100, time: 300) }

  bot.every(5000) { |r| r.blink(150) }

  bot.speaker volume_db: -3
  bot.hear aec: 1, barge: 1

  bot.release_after 15_000
end.run
