require 'test/unit'
require 'needs_plutil'
require 'fileutils'
require 'socket'
require 'pc_lifecycle'

class PcLifecycleTest < Test::Unit::TestCase
  include NeedsPlutil

  DIR     = "/tmp/pc_lifecycle_test_#{Process.pid}"
  APP_DIR = "/tmp/pc_lifecycle_test_app_#{Process.pid}"
  LOGDIR  = "/tmp/pc_lifecycle_test_log_#{Process.pid}"
  VM_APP  = File.join(APP_DIR, "App.app")
  VM_BIN  = File.join(VM_APP, "Contents", "MacOS", "picoruby")

  def setup
    @calls = []
    @holder = nil
    @loaded = false
    @ports_ok = true
    @status = { link: "held", connects: 1 }
    @bootstrap_result = ["", true]
    FileUtils.mkdir_p(File.dirname(VM_BIN))
    FileUtils.touch(VM_BIN)
  end

  def teardown
    FileUtils.rm_rf(DIR)
    FileUtils.rm_rf(APP_DIR)
    FileUtils.rm_rf(LOGDIR)
  end

  def config(**over)
    { root: "/repo", vm_app: VM_APP, port: 8787,
      prefix: "StackChan", ble_fake: true, stub: true,
      logdir: LOGDIR, ns: "it" }.merge(over)
  end

  def subject(sleep_fn: nil, clock_fn: nil, **over)
    PcLifecycle.new(
      config(**over), dir: DIR,
      runner: ->(*argv) {
        @calls << argv
        return @bootstrap_result if argv[0..1] == %w[launchctl bootstrap]
        return ["", @loaded] if argv[0..1] == %w[launchctl print]
        ["", true]
      },
      waiter:   ->(_port, _timeout) { @ports_ok },
      releaser: ->(_port, _timeout) { @holder },
      verifier: ->(_port) { @status },
      sleep_fn: sleep_fn,
      clock_fn: clock_fn,
    )
  end

  def launchctl_verbs
    @calls.select { |a| a.first == "launchctl" }.map { |a| [a[1], a.last.split("/").last] }
  end

  def test_up_writes_the_plist_from_the_requested_config
    needs_plutil
    subject.up
    plist = File.read(File.join(DIR, "com.bash0c7.stackchan-it-daemon.plist"))
    assert_match(/STACKCHAN_STUB/, plist)
    assert_match(/boot_daemon\.rb/, plist)
  end

  def test_up_always_boots_out_before_bootstrapping
    needs_plutil
    subject.up
    assert_equal [["bootout", "com.bash0c7.stackchan-it-daemon"],
                  ["bootstrap", "com.bash0c7.stackchan-it-daemon.plist"]],
                 launchctl_verbs.reject { |verb, _| verb == "print" }
    assert_false @calls.any? { |a| a[1] == "kickstart" }
  end

  def test_up_waits_for_the_job_to_unload_before_bootstrapping
    @loaded = true
    start = Time.now
    reads = [start, start + PcLifecycle::UNLOAD_WAIT_S + 1]
    clock = -> { reads.size > 1 ? reads.shift : reads.first }
    error = assert_raise(PcLifecycle::Error) {
      subject(sleep_fn: ->(_s) {}, clock_fn: clock).up
    }
    assert_match(/was still loaded/, error.message)
    assert_false @calls.any? { |a| a[1] == "bootstrap" }
  end

  def test_a_second_up_installs_the_new_configuration
    needs_plutil
    subject(stub: true).up
    @calls.clear
    subject(stub: false).up
    plist = File.read(File.join(DIR, "com.bash0c7.stackchan-it-daemon.plist"))
    assert_not_match(/STACKCHAN_STUB/, plist)
    assert_equal [["bootout", "com.bash0c7.stackchan-it-daemon"],
                  ["bootstrap", "com.bash0c7.stackchan-it-daemon.plist"]],
                 launchctl_verbs.reject { |verb, _| verb == "print" }
  end

  def test_the_port_check_never_opens_a_connection
    server = TCPServer.new("127.0.0.1", 0)
    port = server.addr[1]
    assert_true subject.send(:wait_for_port, port, 5)
    pending = begin
                server.accept_nonblock
              rescue IO::WaitReadable
                nil
              end
    assert_nil pending, "the port check opened a connection to the port it was checking"
  ensure
    server&.close
  end

  def test_up_fails_when_a_port_never_comes_up
    needs_plutil
    @ports_ok = false
    assert_raise(PcLifecycle::Error) { subject.up }
  end

  def test_up_fails_when_the_daemon_never_connected
    error = assert_raise(PcLifecycle::Error) { subject.send(:check_status, { link: "released", connects: 0 }) }
    assert_match(/has not connected to the robot/, error.message)
  end

  def test_a_link_released_after_its_first_connect_passes
    status = { link: "released", connects: 1, releases: 1 }
    assert_equal status, subject.send(:check_status, status)
  end

  def test_a_busy_robot_fails_without_allow_busy
    error = assert_raise(PcLifecycle::Error) { subject.send(:check_status, { link: "busy", connects: 0 }) }
    assert_match(/robot is held by another controller or unreachable: /, error.message)
  end

  def test_a_busy_robot_passes_with_allow_busy
    status = { link: "busy", connects: 0 }
    assert_equal status, subject(allow_busy: true).send(:check_status, status)
  end

  def test_up_fails_when_the_status_shows_no_connect
    needs_plutil
    @status = { link: "released", connects: 0 }
    assert_raise(PcLifecycle::Error) { subject.up }
  end

  def test_up_fails_when_the_daemon_never_answers_status
    needs_plutil
    @status = nil
    error = assert_raise(PcLifecycle::Error) { subject.up }
    assert_match(/did not answer status/, error.message)
  end

  def test_up_refuses_when_something_outside_launchd_still_holds_the_port
    @holder = "ruby     38562 bash   10u  IPv4 0x0      0t0  TCP *:8787 (LISTEN)"
    error = assert_raise(PcLifecycle::Error) { subject.up }
    assert_true error.message.include?(@holder)
    assert_false @calls.any? { |a| a[1] == "bootstrap" }
  end

  def test_up_leaves_no_plist_behind_when_the_port_owner_is_refused
    @holder = "ruby     38562 bash   10u  IPv4 0x0      0t0  TCP *:8787 (LISTEN)"
    assert_raise(PcLifecycle::Error) { subject.up }
    assert_empty Dir[File.join(DIR, "*.plist")]
  end

  def test_up_fails_when_bootstrap_itself_fails
    needs_plutil
    @bootstrap_result = ["bootstrap refused", false]
    error = assert_raise(PcLifecycle::Error) { subject.up }
    assert_match(/bootstrap refused/, error.message)
  end

  def test_up_creates_the_log_directory
    needs_plutil
    FileUtils.rm_rf(LOGDIR)
    subject.up
    assert_true Dir.exist?(LOGDIR)
  end

  def test_up_refuses_when_the_app_bundle_binary_is_missing
    File.unlink(VM_BIN)
    error = assert_raise(PcLifecycle::Error) { subject.up }
    assert_match(/pc:app_bundle/, error.message)
  end

  def test_down_boots_out_the_job_and_removes_its_plist
    needs_plutil
    subject.up
    @calls.clear
    subject.down
    assert_equal [["bootout", "com.bash0c7.stackchan-it-daemon"]], launchctl_verbs
    assert_empty Dir[File.join(DIR, "*.plist")]
  end

  def test_the_file_loads_the_way_tools_pc_loads_it_without_ilib
    path = File.expand_path("../lib/pc_lifecycle", __dir__)
    ok = system(RbConfig.ruby, "-e", "require_relative #{path.inspect}",
                out: File::NULL, err: File::NULL)
    assert_true ok, "lib/pc_lifecycle.rb does not load without -Ilib — pc:up would raise LoadError"
  end
end
