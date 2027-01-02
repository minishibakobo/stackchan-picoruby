class GattTest < Picotest::Test
  def services
    [
      { characteristics: [{ uuid128: "other", value_handle: 3, descriptors: [] }] },
      { characteristics: [
        { uuid128: StackChan::Controller::Gatt.drb_rx_uuid, value_handle: 0x11, descriptors: [] },
        { uuid128: StackChan::Controller::Gatt.drb_tx_uuid, value_handle: 0x14,
          descriptors: [{ uuid128: "x", handle: 0x15 }, { uuid128: StackChan::Controller::Gatt.cccd_uuid, handle: 0x16 }] },
      ] },
    ]
  end

  def test_find_characteristic_across_services
    assert_equal 0x11, StackChan::Controller::Gatt.find_characteristic(services, StackChan::Controller::Gatt.drb_rx_uuid)[:value_handle]
    assert_equal 0x14, StackChan::Controller::Gatt.find_characteristic(services, StackChan::Controller::Gatt.drb_tx_uuid)[:value_handle]
    assert_nil StackChan::Controller::Gatt.find_characteristic(services, "missing")
  end

  def test_cccd_handle_of_drb_tx_and_nil_otherwise
    tx = StackChan::Controller::Gatt.find_characteristic(services, StackChan::Controller::Gatt.drb_tx_uuid)
    rx = StackChan::Controller::Gatt.find_characteristic(services, StackChan::Controller::Gatt.drb_rx_uuid)
    assert_equal 0x16, StackChan::Controller::Gatt.cccd_handle(tx)
    assert_nil StackChan::Controller::Gatt.cccd_handle(rx)
    assert_nil StackChan::Controller::Gatt.cccd_handle(nil)
  end

  def hex(bytes) = bytes.unpack("H*")[0]

  def test_the_robot_and_the_mac_know_the_same_uuids
    gatt = StackChan::Controller::Gatt
    assert_equal "6e400004b5a3f393e0a9e50e24dcca9e", hex(gatt.drb_rx_uuid)
    assert_equal "6e400005b5a3f393e0a9e50e24dcca9e", hex(gatt.drb_tx_uuid)
    assert_equal "0000290200001000800000805f9b34fb", hex(gatt.cccd_uuid)
  end

  def test_a_standard_uuid_is_told_by_four_digits_and_another_by_eight
    gatt = StackChan::Controller::Gatt
    assert_equal ["2902", "6e400004"], [gatt.cccd_uuid, gatt.drb_rx_uuid].map { |uuid| gatt.short_uuid(uuid) }
    assert_equal ["?", "?", "?"], [nil, "", "\0" * 15].map { |uuid| gatt.short_uuid(uuid) }
  end
end
