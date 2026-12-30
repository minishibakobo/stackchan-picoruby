class CentralTest < Picotest::Test
  DRX  = 0x21
  DTX  = 0x24
  DCCCD = 0x26

  def gatt_services
    FakeRobotRadio.gatt_services
  end

  def build_central(radio)
    StackChan::Controller::Central.new(
      name_prefix: "StackChan",
      radio: radio,
      log_fn: ->(line) { @logs << line },
    )
  end

  def setup
    FakeClock.reset(1000)
    @logs = []
    @radio = FakeRobotRadio.new
    @central = build_central(@radio)
    @central.connect
    FakeClock.sleeps.clear
    @logs.clear
  end

  def test_connect_subscribes_the_drb_tx_and_settles_200ms
    radio = FakeRobotRadio.new
    sleeps_before = FakeClock.sleeps.size
    build_central(radio).connect
    assert_equal [[DCCCD, "\x01\x00"]], radio.descriptor_writes
    total = 0
    FakeClock.sleeps[sleeps_before, FakeClock.sleeps.size].each { |ms| total += ms }
    assert_equal StackChan::Controller::Central::SUBSCRIBE_SETTLE_MS, total
    assert_equal 1, radio.connect_and_discover_calls
  end

  def test_connect_without_advertiser_raises
    radio = FakeRadio.new(services: gatt_services, target: nil)
    assert_raise(StackChan::Controller::ConnectionError) { build_central(radio).connect }
  end

  def test_connect_without_drb_pair_raises
    radio = FakeRadio.new(services: [])
    assert_raise(StackChan::Controller::ConnectionError) { build_central(radio).connect }
  end

  def services_without_cccd(uuid)
    services = gatt_services
    services[0][:characteristics].each { |c| c[:descriptors] = [] if c[:uuid128] == uuid }
    services
  end

  def test_connect_whose_discovery_stopped_before_the_drb_cccd_raises_and_subscribes_nothing
    radio = FakeRadio.new(services: services_without_cccd(StackChan::Controller::Gatt.drb_tx_uuid))
    assert_raise(StackChan::Controller::ConnectionError) { build_central(radio).connect }
    assert_equal [], radio.descriptor_writes
  end

  def connect_error_message(radio)
    build_central(radio).connect
    nil
  rescue StackChan::Controller::ConnectionError => e
    e.message
  end

  def gap_uuid
    [0x00, 0x00, 0x2a, 0x00, 0x00, 0x00, 0x10, 0x00,
     0x80, 0x00, 0x00, 0x80, 0x5f, 0x9b, 0x34, 0xfb].pack("C*")
  end

  def test_connect_with_empty_discovery_says_nothing_was_discovered
    message = connect_error_message(FakeRadio.new(services: []))
    assert_equal "dRuby pair not found; discovered services=0 characteristics=none", message
  end

  def test_connect_with_foreign_table_lists_the_characteristics_found
    gatt = StackChan::Controller::Gatt
    services = [
      { characteristics: [{ uuid128: gap_uuid, value_handle: 3, descriptors: [] }] },
      { characteristics: [
        { uuid128: gatt.base_uuid(0x00, 0x03), value_handle: 5, descriptors: [] },
        { uuid128: gatt.base_uuid(0x00, 0x02), value_handle: 7, descriptors: [] },
      ] },
    ]
    message = connect_error_message(FakeRadio.new(services: services))
    assert_equal "dRuby pair not found; discovered services=2 characteristics=2a00,6e400003,6e400002", message
  end

  def test_connect_without_drb_cccd_reports_the_discovery
    radio = FakeRadio.new(services: services_without_cccd(StackChan::Controller::Gatt.drb_tx_uuid))
    message = connect_error_message(radio)
    assert_equal "dRuby TX CCCD not found; discovery did not finish; discovered services=1 characteristics=6e400004,6e400005", message
  end

  def robot_of(version)
    radio = FakeRobotRadio.new
    radio.remote.define_singleton_method(:about) { ["<about:version:#{version},commit:1234567-dirty>\n"] }
    radio
  end

  def refusal(radio)
    central = build_central(radio)
    central.connect
    nil
  rescue StackChan::Controller::OtherVersion => e
    assert_false central.connected?
    e.message
  end

  def test_a_robot_of_the_same_version_connects_and_its_version_and_commit_are_known
    central = build_central(robot_of(StackChan::VERSION))
    central.connect
    assert_equal [StackChan::VERSION, "1234567-dirty"], [central.robot_version, central.robot_commit]
  end

  def test_a_robot_of_another_version_is_let_go_with_both_versions_in_the_reason
    message = refusal(robot_of("0.9.0"))
    assert_true message.to_s.include?("robotの版は0.9.0、こちらの版は1.2.3")
  end

  def test_a_robot_from_before_versions_is_let_go_as_unknown
    radio = FakeRobotRadio.new
    radio.remote.exposed.delete(:about)
    radio.instance_variable_set(:@responder, DRbBle::Responder.new(radio.remote, allow: radio.remote.exposed - [:about]))
    assert_true refusal(radio).to_s.include?("分からない")
  end

  def test_a_robot_that_never_says_its_version_is_a_failed_connect
    message = connect_error_message(FakeRadio.new(services: gatt_services))
    assert_equal "the robot did not say its version", message
  end

  def test_not_connected_raises
    central = build_central(FakeRadio.new(services: gatt_services))
    assert_raise(StackChan::Controller::ConnectionError) { central.send { |b| b.face(:joy) } }
  end
end
