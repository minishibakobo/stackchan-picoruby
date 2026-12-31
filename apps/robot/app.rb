require 'spi'
require 'gpio'
require 'i2c'
require 'machine'
require 'uart'
require 'ili9342'
require 'py32-io-expander'
require 'scservo'
require 'ble'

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

  bot.on_touch(:back)  { |r| r.face(:joy);   r.led(:both,  [0, 60, 0],  flash: 300); r.say("なでてくれて、ありがとう。") }
  bot.on_touch(:right) { |r| r.face(:smile); r.led(:right, [60, 30, 0], flash: 300); r.say("えへへ、うれしいな。") }
  bot.on_touch(:left)  { |r| r.face(:joy);   r.led(:left,  [60, 0, 30], flash: 300); r.say("もっと、なでてほしいな。") }

  bot.on_tap do |r, _x, _y|
    r.face(:surprised, back_to: :joy, after: 600)
    r.led(:both, [60, 60, 0], flash: 600)
  end

  bot.on_motion { |r, x, _amount| r.turn(x * 30 / 100, time: 300) }

  bot.every(5000) { |r| r.blink(150) }

  bot.speaker volume_db: -3
  bot.hear aec: 1, barge: 1

  bot.release_after 15_000

  bot.home_switch("おはよう") { |r, on| r.face(on ? :joy : :neutral); r.say(on ? "おはよう。" : "またね。") }
  bot.home_switch("iPhoneモード") { |_r, on| sleep_ms 500; StackchanHome.restart_as_phone if on }
  bot.home_command("stackchan.say", "Say a short Japanese sentence aloud.", { text: "string" }) { |r, given| r.say(given["text"].to_s) }
  bot.home_command("stackchan.face", "Change the face: neutral, smile, joy, surprised, sad or angry.", { name: "string" }) { |r, given| r.face(given["name"].to_s.to_sym) }
  bot.remote(:home_mode) { StackchanHome.restart_as_home }
end.run
