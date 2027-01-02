module StackchanDesk
  class << self
    attr_accessor :bytes, :calls

    def clear(size = 0)
      @bytes = ("\0" * size).b
      @calls = []
    end

    def stackchan_desk_take(buffer, at, bytes, from)
      on_the_desk(from, bytes)
      buffer.set_string(@bytes, at, bytes, from) if bytes > 0
    end

    def stackchan_desk_give(buffer, at, bytes, to)
      on_the_desk(to, bytes)
      @bytes[to, bytes] = buffer.get_string(at, bytes)
    end

    def stackchan_ear_port_duck(on) = @calls << [:duck, on]
    def stackchan_ear_port_cut = @calls << :cut

    private

    def on_the_desk(at, bytes)
      raise "#{bytes} bytes at #{at} of #{@bytes.bytesize}" if at < 0 || bytes < 0 || at + bytes > @bytes.bytesize
    end
  end
end
