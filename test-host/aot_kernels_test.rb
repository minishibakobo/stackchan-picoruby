require 'test/unit'
require_relative '../lib/aot_kernels'

class AotKernelsTest < Test::Unit::TestCase
  def test_env_names_the_checkouts_the_firmware_gems_are_written_with
    env = AotKernels.env('/r')
    assert_equal '/r/build/aot/spinel-mrbgem', env.fetch('SPINEL_MRBGEM_DIR')
    assert_equal '/r/build/aot/c-mrbgem', env.fetch('C_MRBGEM_DIR')
  end
end
