module StackchanHome
  class << self
    attr_accessor :home, :online, :setup_code
    attr_reader :presses, :restarts

    def reset
      @home = false
      @online = false
      @setup_code = "123-45-670"
      @presses = 0
      @restarts = []
    end

    def home? = @home
    def online? = @online
    def press = @presses += 1
    def restart_as_home = @restarts << :home
    def restart_as_phone = @restarts << :phone
  end

  reset
end

module StackchanCall
  class << self
    attr_accessor :ready, :on, :accepts
    attr_reader :starts, :hang_ups

    def reset
      @ready = false
      @on = false
      @accepts = true
      @starts = 0
      @hang_ups = 0
    end

    def ready? = @ready
    def on? = @on
    def hang_up = @hang_ups += 1

    def start
      return false unless @accepts
      @starts += 1
      @on = true
    end
  end

  reset
end

module HomeKit
  class Error < StandardError; end

  class Switch
    attr_reader :name

    def initialize(name)
      @name = name
    end

    def on(&block)
      @on = block
      self
    end

    def off(&block)
      @off = block
      self
    end

    def write(value) = (value ? @on : @off).call
  end

  class Accessory
    class << self
      attr_accessor :made, :broken
    end

    attr_reader :name, :switches, :setup_code, :starts, :writes

    def initialize(name, *switches, setup_code:)
      @name = name
      @switches = switches
      @setup_code = setup_code
      @starts = 0
      @writes = []
      Accessory.made = self
    end

    def start
      raise Error, "start failed" if Accessory.broken
      @starts += 1
      self
    end

    def process
      while write = @writes.shift
        @switches[write[0]].write(write[1])
      end
    end
  end
end

module Muse
  class << self
    attr_reader :commands, :asked, :answers

    def reset
      @commands = {}
      @asked = []
      @answers = []
    end

    def command(name, description, required: {}, &block)
      @commands[name] = [description, required, block]
    end

    def _ready = nil

    def process
      while request = @asked.shift
        @answers << @commands[request[0]][2].call(request[1])
      end
    end
  end

  reset
end
