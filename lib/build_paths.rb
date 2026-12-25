R2P2_ROOT     = File.expand_path("../vendor/R2P2-ESP32", __dir__)
# The host picotest VM is R2P2-ESP32's own picoruby submodule: the same build
# the device runs, so host-VM quirks match device behavior.
PICORUBY_ROOT = ENV["PICORUBY_ROOT"] || File.join(R2P2_ROOT, "components", "picoruby-esp32", "picoruby")
# Storage partition (littlefs, /home). Must match R2P2-ESP32's partitions.csv.
STORAGE_OFFSET = '0x410000'
STORAGE_SIZE   = '0x100000'
PC_APP = ENV["STACKCHAN_PICORUBY_APP"] || File.expand_path("~/Applications/StackchanPico.app")
