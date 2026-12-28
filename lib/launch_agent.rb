require "json"
require "fileutils"

module LaunchAgent
  LABEL_PREFIX = "com.bash0c7.stackchan"

  def self.daemon_label(ns = nil)
    ns ? "#{LABEL_PREFIX}-#{ns}-daemon" : "#{LABEL_PREFIX}-daemon"
  end

  def self.daemon_job(root:, vm_app:, port:, prefix:, ble_fake:, stub:, logdir:, ns: nil)
    vm = File.join(vm_app, "Contents", "MacOS", "picoruby")
    args = [vm,
            File.join(root, "pc", "stackchan-pico", "app", "boot_daemon.rb"),
            root, port.to_s, ble_fake ? "fake" : prefix, logdir, vm]
    job(daemon_label(ns), args, logdir, "daemon").merge("EnvironmentVariables" => stub ? { "STACKCHAN_STUB" => "1" } : {})
  end

  def self.job(label, args, logdir, log_basename)
    log = File.join(logdir, "#{log_basename}.log")
    {
      "Label"             => label,
      "ProgramArguments"  => args,
      "RunAtLoad"         => true,
      "KeepAlive"         => { "SuccessfulExit" => false },
      "StandardOutPath"   => log,
      "StandardErrorPath" => log,
    }
  end

  def self.write(job, dir:)
    FileUtils.mkdir_p(dir)
    path = File.join(dir, "#{job['Label']}.plist")
    json = "#{path}.json"
    File.write(json, JSON.generate(job))
    unless system("plutil", "-convert", "xml1", "-o", path, json)
      raise "plutil failed to convert #{json}"
    end
    File.unlink(json)
    path
  end
end
