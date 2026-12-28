App = StackChan.controller do |c|
  c.hold 10_000

  c.action(:face) do |s, a|
    s.face(a[0].to_sym)
    "OK face=#{a[0]}"
  end

  c.action(:led) do |s, a|
    next "led: side color mode required" if a.size < 3
    s.led(a[0].to_sym, a[1].to_sym, mode: a[2].to_sym)
    "OK led=#{a[0]}/#{a[1]}/#{a[2]}"
  end

  c.action(:servo) do |s, a|
    detail = s.servo(yaw_left: a.int("yaw-left"), yaw_right: a.int("yaw-right"), pitch_up: a.int("pitch-up"),
                     time_ms: a.int("time"), velocity: a.int("velocity"))
    "servo detail=#{detail.inspect}"
  end

  c.action(:torque) do |s, a|
    on = a[0] == "on"
    s.torque(on)
    "OK torque=#{on ? 'on' : 'off'}"
  end

  c.action(:selftest) do |s, _a|
    "OK selftest detail=#{s.selftest.inspect}"
  end

  c.action(:tell) do |s, a|
    s.tell(a.text) ? "OK tell" : "NG tell: the robot did not speak"
  end

  c.action(:play) do |s, a|
    s.play(a[0], a[1])
  end

  c.action(:stop) { |s, _a| s.stop ? "OK stop" : "nothing is playing" }

  c.action(:chat, flags: ["no-speak"]) do |s, a|
    reply = s.chat(a.text, speak: !a.flag?("no-speak"))
    reply ? "reply=#{reply}" : "reply=(none)"
  end

  c.action(:photo) do |s, a|
    next "photo: a file path required" unless a[0]
    jpeg = a[1] ? s.photo(a[1].to_i) : s.photo
    File.open(a[0], "wb") { |f| f.write(jpeg) }
    "OK photo=#{a[0]} bytes=#{jpeg.bytesize}"
  end

  c.action(:look) do |s, _a|
    reply = s.look
    reply ? "reply=#{reply}" : "reply=(none)"
  end

  c.action(:watch) do |s, a|
    seconds = a[0] == "off" ? nil : (a[0] || "60").to_i
    s.watch(seconds) ? "OK watch=#{seconds || 'off'}" : "NG watch: #{seconds ? 'from 1 to 600 seconds' : 'the camera is off'}"
  end

  c.action(:listen) do |s, _a|
    text = s.listen
    "heard=#{text || '(nothing)'}"
  end

  c.action(:talk) { |s, _a| "OK talk=#{s.converse}" }

  c.on_tap { |s, _x, _y| s.converse }
  c.on_reply { |s, _text| s.face(:smile) }
end
