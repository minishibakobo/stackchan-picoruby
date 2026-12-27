require 'test/unit'
require 'open3'
require 'socket'
require 'timeout'
require 'tmpdir'

class DaemonExitTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  VM = File.join(ROOT, 'vendor/R2P2-ESP32/components/picoruby-esp32/picoruby/build/host/bin/picoruby')
  BOOT = File.join(ROOT, 'pc/stackchan-pico/app/boot_daemon.rb')

  def test_a_daemon_that_cannot_serve_exits_as_a_failure_so_that_launchd_restarts_it
    assert File.executable?(VM), "#{VM} is missing; build the firmware once (bin/picorake r2p2:build)"
    taken = TCPServer.new('127.0.0.1', 0)
    Dir.mktmpdir do |dir|
      out, status = Timeout.timeout(20) do
        Open3.capture2e({ 'STACKCHAN_STUB' => '1' }, VM, BOOT, ROOT, taken.addr[1].to_s, 'fake', dir)
      end
      assert_match(/FATAL/, out)
      assert_equal 1, status.exitstatus
    end
  ensure
    taken&.close
  end
end
