R2P2_ROOT     = File.expand_path("../vendor/R2P2-ESP32", __dir__)
PICORUBY_ROOT = ENV["PICORUBY_ROOT"] || File.join(R2P2_ROOT, "components", "picoruby-esp32", "picoruby")
STORAGE_OFFSET = '0x910000'
STORAGE_SIZE   = '0x100000'
PC_APP = ENV["STACKCHAN_PICORUBY_APP"] || File.expand_path("~/Applications/StackchanPico.app")
