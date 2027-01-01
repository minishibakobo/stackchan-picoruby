require 'test/unit'
require 'fileutils'
require 'open3'
require 'robot_mcp'
require 'socket'
require 'timeout'

class RobotMcpTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  VM = File.join(ROOT, 'vendor/R2P2-ESP32/components/picoruby-esp32/picoruby/build/host/bin/picoruby')
  BOOT = File.join(ROOT, 'pc/stackchan-pico/app/boot_daemon.rb')

  class Daemon
    attr_reader :calls
    attr_accessor :results, :touches

    def initialize
      @calls = []
      @results = {}
      @touches = []
    end

    def status = { link: 'held', connects: 2 }

    def act(verb, args)
      @calls << [verb, *args]
      File.binwrite(args[0], "\xFF\xD8photo\xFF\xD9".b) if verb == 'photo'
      @results.fetch(verb) { { status: :ok, out: "OK #{verb}", message: nil } }
    end

    def remote(name, args)
      @calls << [:remote, name, *args]
      { status: :ok, out: ["<#{name}:1>\n"], message: nil }
    end

    def poll_touch = @touches.shift
  end

  def setup
    @daemon = Daemon.new
    @dir = Dir.mktmpdir
    @robot = RobotMcp.new(@daemon, logdir: @dir, version: '1.2.3', to_wav: ->(from, to) { FileUtils.cp(from, to) })
  end

  def teardown = FileUtils.rm_rf(@dir)

  def ask(name, **given) = @robot.answer(name, given).to_h
  def said(result) = result[:content].filter_map { |part| part[:text] }

  def test_each_tool_gives_the_daemon_one_action
    { face: { name: 'joy' }, led: { side: 'left', colour: 'red' }, torque: { on: false }, say: { text: 'やあ' }, stop: {}, watch: { seconds: 0 }, listen: {}, selftest: {},
      volume: { db: -6 }, head: { yaw_left: 40, pitch_up: 10 } }.each { |name, given| assert_equal false, ask(name, **given)[:isError] }
    assert_equal [%w[face joy], %w[led left red solid], %w[torque off], %w[tell やあ], %w[stop], %w[watch off], %w[listen], %w[selftest], %w[amp_volume -6],
                  %w[servo --yaw-left 40 --pitch-up 10 --time 500]], @daemon.calls
    @daemon.calls.clear
    ask(:led, side: 'both', colour: 'off')
    ask(:volume)
    ask(:watch, seconds: 30)
    assert_equal [%w[led both off off], %w[amp_volume], %w[watch 30]], @daemon.calls
  end

  def test_an_answer_says_what_the_robot_said_and_how_long_it_took
    assert_equal 'link=held connects=2', said(ask(:status)).first
    first, took = said(ask(:readings, name: 'pace'))
    assert_equal '<pace:1>', first
    assert_match(/\Atook_ms=\d+\z/, took)
  end

  def test_what_went_wrong_is_an_error_and_not_an_answer
    @daemon.results['face'] = { status: :busy, out: nil, message: 'held' }
    @daemon.results['tell'] = { status: :error, out: nil, message: 'link lost' }
    assert_equal [true, ['IOError: busy: held']], ask(:face, name: 'joy').then { |r| [r[:isError], said(r)] }
    assert_equal [true, ['IOError: link lost']], ask(:say, text: 'a').then { |r| [r[:isError], said(r)] }
    gone = RobotMcp.new(DRb::DRbObject.new_with_uri('druby://127.0.0.1:1'), logdir: @dir, version: '1.2.3').answer(:status, {}).to_h
    assert_equal true, gone[:isError]
    assert_match(/pc:up/, said(gone).first)
  end

  def test_a_photo_comes_back_as_a_picture
    image = ask(:photo)[:content].find { |part| part[:type] == 'image' }
    assert_equal 'image/jpeg', image[:mimeType]
    assert_equal "\xFF\xD8photo\xFF\xD9".b, image[:data].unpack1('m0')
  end

  def test_a_sound_file_is_converted_and_what_was_made_is_gone
    song = File.join(@dir, 'song.mp3')
    File.write(song, 'sound')
    ask(:play, path: song)
    verb, wav, title = @daemon.calls.first
    assert_equal %w[play song], [verb, title]
    assert_false File.exist?(wav)
    assert_equal true, ask(:play, path: '/nowhere.mp3')[:isError]
  end

  def test_touches_end_when_the_link_does
    @daemon.touches = [{ zone: 0, name: :back }, { tap: [10, 20] }, { released: true }, { tap: [1, 1] }]
    assert_equal "head back\ntap x=10 y=20\nreleased", said(ask(:touches, seconds: 5)).first
  end

  def test_the_log_is_its_last_lines
    File.write(File.join(@dir, 'daemon.log'), (1..9).map { |i| "line #{i}\n" }.join)
    assert_equal "line 8\nline 9\n", said(ask(:log, lines: 2)).first
  end

  def test_no_tool_passes_a_name_of_the_caller_to_the_robot_or_writes_flash
    assert_equal RobotMcp::TOOLS.keys.map(&:to_s), @robot.tools.map(&:tool_name)
    assert_empty RobotMcp::TOOLS.keys.grep(/flash|deploy|firmware|remote|wipe|reset|upload/)
    assert_equal RobotMcp::READINGS.keys, RobotMcp::TOOLS[:readings][1][:name][:enum]
  end

  def free_port
    server = TCPServer.new('127.0.0.1', 0)
    server.addr[1]
  ensure
    server&.close
  end

  def test_a_client_drives_the_real_daemon_through_the_server
    port = free_port
    log = File.join(@dir, 'daemon.log')
    daemon = spawn(VM, BOOT, ROOT, port.to_s, 'fake', @dir, %i[out err] => log)
    Timeout.timeout(20) { sleep 0.1 until File.read(log).include?('listening on') }
    server = MCP::Client::Stdio.new(command: RbConfig.ruby, args: [File.join(ROOT, 'tools/pc.rb'), 'pc:mcp'],
                                    env: { 'STACKCHAN_PORT' => port.to_s, 'STACKCHAN_LOGDIR' => @dir, 'BUNDLE_GEMFILE' => File.join(ROOT, 'Gemfile') }, read_timeout: 20)
    client = MCP::Client.new(transport: server)
    client.connect
    tools = client.tools.to_h { |tool| [tool.name, tool] }
    assert_equal RobotMcp::TOOLS.keys.map(&:to_s), tools.keys
    ask = ->(name, **given) { client.call_tool(tool: tools.fetch(name), arguments: given).fetch('result') }
    assert_equal File.read(File.join(ROOT, 'VERSION')).strip, client.server_implementation['version']
    assert_equal 'OK face=joy', ask.('face', name: 'joy')['content'][0]['text']
    assert_match(/link=held .*last_face=joy/, ask.('status')['content'][0]['text'])
    assert_equal '<pace:fake>', ask.('readings', name: 'pace')['content'][0]['text']
    assert_match(/write_frame/, ask.('log')['content'][0]['text'])
    assert_equal true, ask.('face', name: 'asleep')['isError']
  ensure
    server&.close
    if daemon
      Process.kill('TERM', daemon)
      Process.wait(daemon)
    end
  end
end
