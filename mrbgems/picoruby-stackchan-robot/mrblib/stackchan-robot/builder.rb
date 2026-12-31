module StackChan
  class Robot
    class Builder
      TOUCH_ZONES = { back: 0, right: 1, left: 2 }

      def initialize(robot)
        @robot = robot
      end

      def face(name, **geometry)
        @robot.faces[name] = Face.new(**geometry)
      end

      def face_index(map)
        keys = map.keys
        i = 0
        while i < keys.size
          @robot.face_index[keys[i]] = map[keys[i]]
          i += 1
        end
      end

      def on_boot(&handler)
        require_block(:on_boot, handler)
        @robot.boot_handlers << handler
      end

      def on_touch(zone, &handler)
        require_block(:on_touch, handler)
        index = TOUCH_ZONES[zone]
        raise ArgumentError, "on_touch: zone must be :back, :right or :left, got #{zone.inspect}" unless index
        @robot.touch_handlers[index] = handler
      end

      def on_tap(x: nil, y: nil, &handler)
        require_block(:on_tap, handler)
        unless (x.nil? || x.is_a?(Range)) && (y.nil? || y.is_a?(Range))
          raise ArgumentError, "on_tap: x and y must be Ranges, got #{x.inspect} and #{y.inspect}"
        end
        @robot.tap_handlers << [x, y, handler]
      end

      def on_motion(&handler)
        require_block(:on_motion, handler)
        @robot.motion_handlers << handler
      end

      def hear(**settings)
        names = settings.keys
        i = 0
        while i < names.size
          unless Ear::SETTINGS.include?(names[i]) && settings[names[i]].is_a?(Integer)
            raise ArgumentError, "hear: #{names[i].inspect} => #{settings[names[i]].inspect} is not a setting"
          end
          @robot.ear_settings[names[i]] = settings[names[i]]
          i += 1
        end
      end

      def on_frame(key, &handler)
        require_block(:on_frame, handler)
        raise ArgumentError, "on_frame: key must be a String, got #{key.inspect}" unless key.is_a?(String)
        raise ArgumentError, "on_frame: #{key.inspect} is an engine frame key" if (Dispatcher::FRAME_KEYS + Dispatcher::SYSTEM_KEYS).include?(key)
        @robot.frame_handlers[key] = handler
      end

      def remote(name, &handler)
        require_block(:remote, handler)
        raise ArgumentError, "remote: name must be a Symbol, got #{name.inspect}" unless name.is_a?(Symbol)
        if Remote.new(nil).respond_to?(name, true)
          raise ArgumentError, "remote: #{name.inspect} is already a method of the dRuby front"
        end
        @robot.remote_handlers[name] = handler
      end

      def home_switch(name, &handler)
        require_block(:home_switch, handler)
        @robot.home_switches << [name, handler]
      end

      def home_command(name, description, params = {}, &handler)
        require_block(:home_command, handler)
        @robot.home_commands << [name, description, params, handler]
      end

      def every(ms, &handler)
        require_block(:every, handler)
        unless ms.is_a?(Integer) && ms > 0
          raise ArgumentError, "every: period must be a positive Integer of ms, got #{ms.inspect}"
        end
        @robot.periodic << [ms, handler]
      end

      def speaker(volume_db:)
        AW88298.volume_reg(volume_db)
        @robot.speaker_volume_db = volume_db
      end

      def release_after(ms)
        unless ms.is_a?(Integer) && ms > 0
          raise ArgumentError, "release_after: must be a positive Integer of ms, got #{ms.inspect}"
        end
        @robot.release_after = ms
      end

      private

      def require_block(name, handler)
        raise ArgumentError, "#{name} needs a block" unless handler
      end
    end
  end
end
