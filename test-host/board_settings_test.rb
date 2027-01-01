require 'test/unit'
require_relative '../lib/build_paths'
require_relative '../lib/firmware_inputs'

class BoardSettingsTest < Test::Unit::TestCase
  ROOT = File.expand_path('..', __dir__)
  BOARD = 'mrbgems/picoruby-stackchan-board'

  def read(path) = File.read(File.join(ROOT, path))

  def partitions
    at = 0x9000
    read('build_config/partitions.csv').lines.grep_v(/^\s*(#|$)/).to_h do |line|
      name, _, _, offset, size = line.split(',').map(&:strip)
      at = Integer(offset) unless offset.empty?
      bytes = size.end_with?('M') ? size.to_i << 20 : Integer(size)
      start = at
      at += bytes
      [name, [start, bytes]]
    end
  end

  def test_the_partition_table_littlefs_and_the_tools_agree_on_where_storage_is
    assert_equal [Integer(STORAGE_OFFSET), Integer(STORAGE_SIZE)], partitions.fetch('storage')
    littlefs = read("#{BOARD}/idf/stackchan_board/project_include.cmake")[/LFS_FLASH_TARGET_OFFSET=(0x\h+)/, 1]
    assert_equal Integer(STORAGE_OFFSET), Integer(littlefs)
  end

  def test_the_partitions_fit_the_flash_the_board_settings_name
    megabytes = read('build_config/cores3.sdkconfig')[/^CONFIG_ESPTOOLPY_FLASHSIZE_(\d+)MB=y$/, 1].to_i
    assert_operator partitions.values.map(&:sum).max, :<=, megabytes << 20
  end

  def test_the_board_settings_name_this_repos_partition_table_from_the_r2p2_tree
    named = read('build_config/cores3.sdkconfig')[/^CONFIG_PARTITION_TABLE_CUSTOM_FILENAME="([^"]+)"$/, 1]
    assert_equal File.join(ROOT, 'build_config/partitions.csv'), File.expand_path(named, R2P2_ROOT)
  end

  def test_no_idle_task_feeds_the_task_watchdog_that_the_vm_removes_at_start
    settings = read('build_config/cores3.sdkconfig').lines(chomp: true)
    2.times { |core| assert_includes settings, "CONFIG_ESP_TASK_WDT_CHECK_IDLE_TASK_CPU#{core}=n" }
  end

  def test_a_change_to_the_board_settings_rebuilds_the_qemu_firmware
    %W[build_config/partitions.csv build_config/cores3.sdkconfig build_config/nimble.sdkconfig #{BOARD}].each do |path|
      assert_includes FirmwareInputs::PATHS, path
    end
  end
end
