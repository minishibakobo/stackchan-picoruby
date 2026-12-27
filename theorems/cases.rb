ROOT = File.expand_path("..", __dir__)

module Machine
  def self.delay_ms(_ms) = nil
end

module StackchanDesk
  class << self
    attr_accessor :sent

    def stackchan_desk_take(ring, to, count, from)
      count.times { |i| ring.set_value(:U8, to + i, sent.getbyte(from + i)) }
    end

    def stackchan_desk_give(*) = nil
  end
end

%w[adpcm stream].each { |name| load "#{ROOT}/mrbgems/picoruby-stackchan_logic/kernel/#{name}.rb" }
controller = "#{ROOT}/mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller"
module StackChan; class Controller; end; end
%w[errors adpcm link].each { |name| load "#{controller}/#{name}.rb" }
module StackChan; class Robot; end; end
%w[head handle dispatcher link_loop].each { |name| load "#{ROOT}/mrbgems/picoruby-stackchan-robot/mrblib/stackchan-robot/#{name}.rb" }

NONE = -1000
RANDOM = Random.new(55)

def say(kind, given, seen) = puts([kind, *given, "=>", *seen].join(" "))
def bit(value) = value ? 1 : 0
def set(object, **values) = values.each { |name, value| object.instance_variable_set("@#{name}", value) }
def get(object, *names) = names.map { |name| object.instance_variable_get("@#{name}") }

def codec_cases
  edges = [-32768, -32767, -1, 0, 1, 32766, 32767]
  89.times do |index|
    [*edges, *Array.new(3) { RANDOM.rand(-32768..32767) }].each do |predicted|
      16.times do |code|
        robot = StackchanAdpcm.new
        set(robot, predicted: predicted, index: index)
        robot.decode(code)
        say("decode", [predicted, index, code], [robot.predicted, robot.index])
      end
      [*edges, *Array.new(5) { RANDOM.rand(-32768..32767) }, *Array.new(5) { (predicted + RANDOM.rand(-40..40)).clamp(-32768, 32767) }].each do |sample|
        [StackChan::Controller::Adpcm.new, StackchanAdpcm.new].each do |coder|
          set(coder, predicted: predicted, index: index)
          code = coder.is_a?(StackchanAdpcm) ? coder.encode(sample) : coder.send(:code, sample)
          say("encode", [predicted, index, sample], [code, *get(coder, :predicted, :index)])
        end
      end
    end
  end
end

class Listener
  attr_reader :bytes

  def initialize
    @bytes = []
    @low = nil
  end

  def reset = nil

  def decode(code)
    @low ? (@bytes << (@low | code << 4); @low = nil) : @low = code
    0
  end
end

def ring_cases
  30.times do
    stream = StackchanStreamLogic.new
    stream.open
    listener = Listener.new
    start = RANDOM.rand(32_400..32_767)
    set(stream, coder: listener, at: start)
    events = []
    30.times do
      if RANDOM.rand(2) == 0
        sent = RANDOM.bytes(RANDOM.rand(1..150))
        StackchanDesk.sent = sent
        stream.push(sent.bytesize)
        events.push(sent.bytesize, *sent.bytes)
      else
        stream.send(:play_block)
        events << 0
      end
    end
    say("ring", [start, *events], [*listener.bytes, *get(stream, :at, :kept)])
  end
end

def stream_case(phase, want, kept, seen, quiet, silences, trail, finished, stopped)
  stream = StackchanStreamLogic.new
  stream.open
  set(stream, phase: phase, want: want, kept: kept, seen: seen, quiet_ms: quiet, silences: silences, trail: trail, finished: finished, stopped: stopped)
  result = stream.step
  say("stream", [phase, want, kept, seen, quiet, silences, trail, bit(finished), bit(stopped)],
      [result, *get(stream, :phase, :want, :kept, :seen, :quiet_ms, :silences, :trail)])
end

def stream_cases
  [0, 1, 2].product([2048, 4096], [0, 1, 63, 64, 65, 2047, 2048, 4096, 32_768], [0, 4992, 4984], [0, 1, 300], [0, 13, 14], [false, true], [false, true]) do |phase, want, kept, quiet, silences, trail, finished, stopped|
    [kept, kept + 1].each { |seen| stream_case(phase, want, kept, seen, quiet, silences, trail, finished, stopped) }
  end
end

class Central
  attr_reader :calls

  def initialize(lost, reply)
    @lost = lost
    @reply = reply
    @calls = []
  end

  def lost? = @lost
  def drain = nil
  def reset_link = @calls << :reset

  def keepalive
    @calls << :keepalive
    @lost = true if @reply == 4
    raise StackChan::Controller::ConnectionError, "gone" if @reply == 2
    raise StackChan::Controller::TimeoutError, "silent" if @reply >= 3
    @reply == 1 ? [1] : []
  end
end

STATES = %i[released held quiet busy]

def controller_cases
  now = 100_000
  4.times.to_a.product([10_000, nil], [0, 9_999, 10_000, 10_001], [0, 999, 1000, 1001], [0, 1], [false, true], [true, false], 5.times.to_a) do |state, hold, action, sent, touches, lost, expire, reply|
    central = Central.new(lost, reply)
    link = StackChan::Controller::Link.new(central: central, clock: -> { now }, hold: hold, log: ->(_line) {})
    set(link, state: STATES[state], last_action_at: now - action, last_sent_at: now - sent, touches: [2] * touches)
    link.tick(expire: expire)
    say("controller", [hold || NONE, now, bit(expire), bit(lost), reply, state, now - action, now - sent, touches],
        [STATES.index(link.state), *get(link, :last_action_at, :last_sent_at), link.touches.size, link.status[:releases],
         bit(central.calls.include?(:keepalive)), bit(central.calls.include?(:reset))])
  end
end

class Port
  attr_reader :cuts

  def initialize = @cuts = 0
  def pop_event(timeout_ms:) = "event"
  def event_popped = nil
  def disconnect_central = @cuts += 1
end

Desk = Struct.new(:busy, :sounding) do
  def service(_port) = busy
  def disconnected = nil
  def central_gone = nil
  def tick(_now) = nil
end

def robot_cases
  now = 50_000
  4.times.to_a.product([15_000, nil], [false, true], [false, true], [nil, 0, 14_999, 15_000, 15_001]) do |packet, release, traffic, sounding, age|
    desk = Desk.new(traffic, sounding)
    port = Port.new
    loop = nil
    loop = StackChan::Robot::LinkLoop.new(port: port, ticker: desk, clock: -> { now }, drb: desk, remote: desk, release_after: release,
                                          on_packet: ->(_event) { packet == 1 ? loop.central_arrived : (loop.disconnected if packet == 2) })
    set(loop, active_at: age && now - age)
    loop.tick
    say("robot", [release || NONE, now, packet, bit(traffic), bit(sounding), age ? now - age : NONE], [get(loop, :active_at)[0] || NONE, port.cuts])
  end
end

class Servo
  attr_accessor :at

  def write_pos(raw, time_ms:, speed:) = @at = raw
end

def order
  return [1, RANDOM.rand(-250..250)] if RANDOM.rand(3) == 0
  [0, *Array.new(3) { RANDOM.rand(2) == 0 ? NONE : [RANDOM.rand(0..100), RANDOM.rand(-5..105)].sample(random: RANDOM) }]
end

def head_cases
  500.times do
    yaw = Servo.new
    pitch = Servo.new
    face = Object.new
    dispatcher = StackChan::Robot::Dispatcher.new(display: nil, led: nil, head: StackChan::Robot::Head.new(yaw, pitch), faces: { neutral: face, closed: face }, face_index: {})
    orders = Array.new(12) { order }
    written = orders.flat_map do |kind, *given|
      yaw.at = pitch.at = NONE
      left, right, up = given.map { |x| x == NONE ? nil : x }
      kind == 1 ? dispatcher.turn_head(left, 0) : dispatcher.move_head(left, right, up, 0, 0)
      [yaw.at, pitch.at]
    end
    say("head", [0, *orders.flatten], written)
  end
end

def the_only(what, files, pattern)
  found = files.map { |file| File.read(File.join(ROOT, file))[pattern, 1] or abort "no #{what} in #{file}" }
  abort "#{what} differs: #{found.join(', ')}" unless found.uniq.size == 1
  found[0].delete("_").to_i
end

def number_case
  gem = "mrbgems/picoruby-stackchan-controller/mrblib/stackchan-controller"
  say("numbers", [], [the_only("hold", %w[apps/mac/app.rb apps/ios/app.rb apps/watchos/app.rb], /^\s*c\.hold ([\d_]+)/),
                      StackChan::Controller::Link::KEEPALIVE_MS, the_only("tick", ["#{gem}/daemon.rb"], /TICK_MS = ([\d_]+)/),
                      the_only("timeout", ["#{gem}/central.rb"], /ACK_TIMEOUT_MS\s*= ([\d_]+)/),
                      the_only("release_after", ["apps/robot/app.rb"], /^\s*bot\.release_after ([\d_]+)/)])
end

codec_cases
ring_cases
stream_cases
controller_cases
robot_cases
head_cases
number_case
