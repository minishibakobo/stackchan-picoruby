module StackChan
  def self.robot
    raise ArgumentError, "StackChan.robot needs a block" unless block_given?
    robot = Robot.new
    yield Robot::Builder.new(robot)
    robot.validate
    robot
  end

  class Robot
    class Wiring
      attr_reader :dispatcher, :ticker, :remote, :handle

      def initialize(dispatcher, ticker, remote)
        @dispatcher = dispatcher
        @ticker     = ticker
        @remote     = remote
        @handle     = dispatcher.robot_handle
      end
    end

    attr_reader :faces, :face_index, :boot_handlers, :touch_handlers, :tap_handlers, :motion_handlers,
                :frame_handlers, :remote_handlers, :periodic, :ear_settings, :home_switches, :home_commands
    attr_accessor :release_after, :speaker_volume_db

    def initialize
      @faces           = {}
      @face_index      = {}
      @boot_handlers   = []
      @touch_handlers  = {}
      @tap_handlers    = []
      @motion_handlers = []
      @ear_settings    = {}
      @frame_handlers  = {}
      @remote_handlers = {}
      @periodic        = []
      @home_switches   = []
      @home_commands   = []
      @release_after   = nil
      @speaker_volume_db = nil
    end

    def validate
      raise ArgumentError, "StackChan.robot: face :neutral is not defined" unless @faces[:neutral]
      raise ArgumentError, "StackChan.robot: face :closed is not defined" unless @faces[:closed]
      keys = @face_index.keys
      i = 0
      while i < keys.size
        name = @face_index[keys[i]]
        unless @faces[name]
          raise ArgumentError, "StackChan.robot: face_index #{keys[i].inspect} names undefined face #{name.inspect}"
        end
        i += 1
      end
    end

    def wire(display:, led:, head: nil, touch: nil, speaker: nil, screen: nil, camera: nil, mic: nil, voice: nil, stdout: $stdout)
      screen &&= Screen.new(screen, @tap_handlers)
      dispatcher = Dispatcher.new(
        display: display, led: led, stdout: stdout, head: head, speaker: speaker,
        faces: @faces, face_index: @face_index, frame_handlers: @frame_handlers
      )
      camera &&= Camera.new(camera, dispatcher: dispatcher, handlers: @motion_handlers,
                            badge: Badge.new(display: display, led: led, x: 308, colour: 0xF800, lamp: 11, rgb: [40, 0, 0]))
      ear = mic && ear(mic, display: display, led: led)
      remote = Remote.new(dispatcher, remote_handlers: @remote_handlers, speaker: speaker, head: head,
                          voice: voice || (speaker && Voice.new), screen: screen, camera: camera, ear: ear)
      dispatcher.robot_handle.remote = remote
      ticker = Ticker.new(
        display: display, led: led, touch: touch, dispatcher: dispatcher, remote: remote,
        screen: screen, camera: camera, ear: ear, touch_handlers: @touch_handlers, periodic: @periodic
      )
      Wiring.new(dispatcher, ticker, remote)
    end

    def ear(mic, display:, led:)
      Ear.new(mic, settings: @ear_settings, badge: Badge.new(display: display, led: led, x: 290, colour: 0x001F, lamp: 0, rgb: [0, 0, 40]))
    end

    def run
      serve(Boot, at_home? ? Home : Peripheral)
    end

    def at_home?
      Object.const_defined?(:StackchanHome) && StackchanHome.home?
    end

    def serve(boot, peripheral_class)
      sleep_ms 5000
      devices = boot.run
      devices[:speaker].volume_db = @speaker_volume_db if @speaker_volume_db && devices[:speaker]
      sleep_ms 3000
      puts at_home? ? "[application] home mode starting" : "[application] BLE peripheral starting (infinite advertise)"
      peripheral = peripheral_class.new(
        self,
        display: devices[:display], led: devices[:led], head: devices[:head],
        touch: devices[:touch], speaker: devices[:speaker], screen: devices[:screen],
        camera: devices[:camera], mic: devices[:mic]
      )
      run_on_boot(peripheral.robot_handle)
      peripheral.run
    end

    def run_on_boot(handle)
      i = 0
      while i < @boot_handlers.size
        @boot_handlers[i].call(handle)
        i += 1
      end
    end
  end
end
