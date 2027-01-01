module StackChan
  class Robot
    class Home
      NAME = "StackChan"

      class Button
        def initialize(panel, call)
          @panel = panel
          @call = call
        end

        def poll
          tap = @panel.poll
          press if tap
          tap
        end

        private

        def press
          @call && @call.ready? ? @call.toggle : StackchanHome.press
        end
      end

      attr_reader :robot_handle

      def initialize(robot, display:, led:, head: nil, touch: nil, speaker: nil, screen: nil, camera: nil, mic: nil)
        @robot = robot
        @call = mic && VoiceCall.new(robot.ear(mic, display: display, led: led))
        wiring = robot.wire(display: display, led: led, head: head, touch: touch, speaker: speaker, voice: @call,
                            screen: screen && Button.new(screen, @call))
        @robot_handle = wiring.handle
        @ticker = wiring.ticker
        @accessory = nil
        @refused = false
        offer_commands
      end

      def run
        Muse._ready
        while true
          tick(Machine.board_millis)
          sleep_ms LinkLoop::TICK_MS
        end
      end

      def tick(now_ms)
        open_accessory if !@accessory && !@refused && StackchanHome.online?
        @accessory.process if @accessory
        Muse.process
        @call.tick if @call
        @ticker.tick(now_ms)
      rescue HomeKit::Error => e
        @refused = true
        puts "[application] HomeKit: #{e.message}"
      end

      private

      def offer_commands
        i = 0
        while i < @robot.home_commands.size
          offer(*@robot.home_commands[i])
          i += 1
        end
      end

      def offer(name, description, params, handler)
        Muse.command(name, description, required: params) do |given|
          result = handler.call(@robot_handle, given || {})
          result.is_a?(Hash) ? result : { "done" => result ? true : false }
        end
      end

      def open_accessory
        code = StackchanHome.setup_code
        raise HomeKit::Error, "no setup code" unless code
        @accessory = HomeKit::Accessory.new(NAME, *switches, setup_code: code).start
        @robot_handle.text("HomeKit #{code}")
        puts "[application] HomeKit started"
      end

      def switches
        made = []
        i = 0
        while i < @robot.home_switches.size
          made << switch(*@robot.home_switches[i])
          i += 1
        end
        made
      end

      def switch(name, handler)
        HomeKit::Switch.new(name)
                       .on { handler.call(@robot_handle, true) }
                       .off { handler.call(@robot_handle, false) }
      end
    end
  end
end
