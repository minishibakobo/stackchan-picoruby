App = StackChan.controller do |c|
  c.hold 10_000

  auto = StackChan::Controller::AutoDemo.new(
    faces: [:smile, :joy, :surprised, :neutral, :sad, :angry],
    lights: [[:red, :blue, :solid], [:green, :yellow, :blink], [:blue, :cyan, :breathing], [:yellow, :magenta, :solid],
             [:cyan, :white, :blink], [:magenta, :red, :breathing], [:white, :green, :solid]],
    poses: [{ yaw_left: 40, pitch_up: 10 }, { yaw_right: 40, pitch_up: 0 }, { yaw_left: 0, pitch_up: 25 },
            { yaw_right: 20, pitch_up: 15 }, { yaw_left: 20, pitch_up: 5 }, { yaw_left: 0, pitch_up: 0 }]
  )

  c.action(:amp_volume_down, label: "音量−") { |s, _a| "OK amp_volume=#{s.amp_volume(:down)}" }
  c.action(:amp_volume_up, label: "音量＋") { |s, _a| "OK amp_volume=#{s.amp_volume(:up)}" }

  c.action(:auto_start, label: "自動スタート") { |s, _a| auto.start(s) }
  c.action(:auto_step, label: "自動ステップ") { |s, _a| auto.step(s) }
  c.action(:auto_stop, label: "自動ストップ") { |s, _a| auto.stop(s) }
end
