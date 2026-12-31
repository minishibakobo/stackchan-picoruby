require_relative "adpcm"
require_relative "barge"
require_relative "stream"
require_relative "ear"
require_relative "camera"
require_relative "live"

module StackchanDesk
  ffi_func :stackchan_desk_take, [:ptr, :int, :int, :int], :void
  ffi_func :stackchan_desk_give, [:ptr, :int, :int, :int], :void
  ffi_func :stackchan_ear_port_duck, [:int], :void
  ffi_func :stackchan_ear_port_cut, [], :void
end

module StackchanLogic
  STREAM = StackchanStreamLogic.new
  EAR    = StackchanEarLogic.new
  CAMERA = StackchanCameraLogic.new
  LIVE   = StackchanLiveLogic.new

  #: () -> bool
  def self.stream_open = STREAM.open
  #: (bool) -> void
  def self.stream_close(cut)
    STREAM.close(cut)
    nil
  end
  #: (Integer) -> Integer
  def self.stream_push(bytes) = STREAM.push(bytes)
  #: () -> bool
  def self.stream_finish = STREAM.finish
  #: () -> bool
  def self.stream_stop = STREAM.stop
  #: () -> Integer
  def self.stream_step = STREAM.step
  #: () -> String
  def self.stream_report
    GC.start
    STREAM.report
  end

  #: (bool) -> bool
  def self.ear_start(plain) = EAR.start(plain)
  #: () -> bool
  def self.ear_stop = EAR.stop
  #: () -> bool
  def self.ear_listening = EAR.listening
  #: (Integer) -> Integer
  def self.ear_turn(waited_ms)
    EAR.stop if EAR.plain && !LIVE.wants?(StackchanLiveLogic::SOUND)
    EAR.turn(waited_ms)
  end
  #: (Integer) -> Integer
  def self.ear_read_for_live(room) = EAR.plain ? EAR.read(room) : 0
  #: () -> Integer
  def self.ear_filter = EAR.filter
  #: () -> void
  def self.ear_before
    EAR.before
    nil
  end
  #: (bool) -> bool
  def self.ear_listen(sounding) = EAR.listen(sounding)
  #: (Integer) -> bool
  def self.ear_compare(step) = EAR.compare(step)
  #: (bool) -> void
  def self.ear_after(sounding)
    EAR.after(sounding)
    nil
  end
  #: (Integer) -> Integer
  def self.ear_read(room) = EAR.read(room)
  #: (String, Integer) -> bool
  def self.ear_set(name, value) = EAR.set(name, value)
  #: (Integer) -> bool
  def self.ear_record(samples) = EAR.record_for(samples)
  #: (Integer, Integer) -> Integer
  def self.ear_tape(at, room) = EAR.tape(at, room)
  #: (bool) -> bool
  def self.ear_probe(sounding) = EAR.probe(sounding)
  #: () -> bool
  def self.probe_begin = EAR.probe_begin
  #: () -> void
  def self.probe_noise
    EAR.probe_noise
    nil
  end
  #: () -> bool
  def self.probe_heard = EAR.probe_heard?
  #: (Integer) -> void
  def self.probe_lag(lag)
    EAR.probe_lag(lag)
    nil
  end
  #: () -> void
  def self.probe_score
    EAR.probe_score
    nil
  end
  #: () -> void
  def self.probe_end
    EAR.probe_end
    nil
  end
  #: (Integer, Integer, Integer, Integer, Integer, String) -> String
  def self.ear_report(aec, aec_us, aec_us_max, chunk_us, chunk_us_max, port)
    GC.start
    EAR.report(aec, aec_us, aec_us_max, chunk_us, chunk_us_max, port)
  end

  #: (Integer) -> bool
  def self.camera_needs_start(interval) = CAMERA.needs_start?(interval)
  #: () -> void
  def self.camera_start
    CAMERA.start
    nil
  end
  #: (String) -> void
  def self.camera_refuse(error)
    CAMERA.refuse(error)
    nil
  end
  #: () -> void
  def self.camera_stop
    CAMERA.stop
    nil
  end
  #: () -> Integer
  def self.camera_step = CAMERA.step
  #: () -> Integer
  def self.camera_interval = CAMERA.interval
  #: () -> bool
  def self.camera_up = CAMERA.up
  #: () -> void
  def self.camera_closed
    CAMERA.closed
    nil
  end
  #: (String, Integer) -> void
  def self.camera_brought_up(failure, ms)
    CAMERA.brought_up(failure, ms)
    nil
  end
  #: () -> void
  def self.camera_dropped
    CAMERA.dropped
    nil
  end
  #: () -> Integer
  def self.camera_slot = CAMERA.slot
  #: () -> void
  def self.camera_halve
    CAMERA.halve
    nil
  end
  #: () -> void
  def self.camera_half_line
    CAMERA.half_line
    nil
  end
  #: () -> void
  def self.camera_shrink
    CAMERA.shrink
    nil
  end
  #: () -> void
  def self.camera_line
    CAMERA.line
    nil
  end
  #: (Integer) -> Integer
  def self.camera_seen(ms) = CAMERA.seen(ms)
  #: (Integer, Integer) -> bool
  def self.camera_developed(size, ms) = CAMERA.developed(size, ms)
  #: (Integer) -> void
  def self.camera_rested(stack_free)
    CAMERA.rested(stack_free)
    nil
  end
  #: () -> Integer
  def self.camera_state = CAMERA.state
  #: () -> Integer
  def self.camera_thumbnail = CAMERA.thumbnail
  #: (Integer) -> bool
  def self.camera_shoot(quality) = CAMERA.shoot(quality)
  #: () -> Integer
  def self.camera_jpeg_size = CAMERA.jpeg_size
  #: (Integer, Integer) -> String
  def self.camera_report(internal_free, internal_least)
    GC.start
    CAMERA.report(internal_free, internal_least)
  end

  #: (Integer) -> void
  def self.live_open(quality)
    LIVE.open(quality)
    nil
  end
  #: () -> void
  def self.live_close
    LIVE.close
    nil
  end
  #: () -> Integer
  def self.live_quality = LIVE.quality
  #: () -> bool
  def self.live_wipe = LIVE.wipe?
  #: (Integer) -> void
  def self.live_linked(link)
    LIVE.linked(link)
    nil
  end
  #: (Integer) -> bool
  def self.live_wants(kind) = LIVE.wants?(kind)
  #: (Integer) -> Integer
  def self.live_slot(kind) = LIVE.slot(kind)
  #: (Integer) -> Integer
  def self.live_number(kind) = LIVE.number(kind)
  #: (Integer) -> Integer
  def self.live_last_number(kind) = LIVE.last_number(kind)
  #: (Integer) -> Integer
  def self.live_streams(kind) = LIVE.streams(kind)
  #: () -> Integer
  def self.live_picture_stream = LIVE.picture_stream
  #: () -> Integer
  def self.live_cut = LIVE.cut
  #: () -> Integer
  def self.live_code = LIVE.code
  #: () -> void
  def self.live_hear_setup
    LIVE.hear_setup
    nil
  end
  #: (Integer, bool) -> void
  def self.live_answer(kind, agreed)
    LIVE.answer(kind, agreed)
    nil
  end
  #: (Integer) -> void
  def self.live_refuse_sound(reason)
    LIVE.refuse_sound(reason)
    nil
  end
  #: () -> Integer
  def self.live_refused = LIVE.refused
  #: (Integer) -> bool
  def self.live_answered(kind) = LIVE.answered?(kind)
  #: (Integer) -> void
  def self.live_fail(code)
    LIVE.fail(code)
    nil
  end
  #: () -> bool
  def self.live_late = LIVE.late?
  #: (Integer, Integer, Integer, Integer) -> bool
  def self.live_fill(kind, slot, from, upto) = LIVE.fill(kind, slot, from, upto)
  #: () -> bool
  def self.live_waiting = LIVE.waiting?
  #: (Integer) -> Integer
  def self.live_turn(room) = LIVE.turn(room)
  #: () -> Integer
  def self.live_sending = LIVE.sending
  #: () -> Integer
  def self.live_at = LIVE.at
  #: () -> Integer
  def self.live_count = LIVE.count
  #: () -> bool
  def self.live_last = LIVE.last?
  #: () -> void
  def self.live_sent
    LIVE.sent
    nil
  end
  #: () -> String
  def self.live_report
    GC.start
    LIVE.report
  end
end
