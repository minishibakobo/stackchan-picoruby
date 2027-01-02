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

  def test_a_new_central_is_neither_connected_nor_lost
    central = StackChan::Controller::Central.new(radio: FakeRadio.new)
    assert_equal [false, false], [central.connected?, central.lost?]
  end

  def test_a_connect_that_found_nobody_names_who_it_looked_for
    radio = FakeRadio.new(services: gatt_services, target: nil)
    central = StackChan::Controller::Central.new(name_prefix: "Dog", radio: radio, log_fn: ->(_line) {})
    assert_equal "no Dog advertiser found", connect_error_of(central)
  end

  def connect_error_of(central)
    central.connect
    nil
  rescue StackChan::Controller::ConnectionError => e
    e.message
  end

  def test_a_robot_that_was_found_but_not_connected_is_a_failed_connect
    radio = FakeRadio.new(services: gatt_services, conn_handle: BLE::HCI_CON_HANDLE_INVALID)
    assert_equal "GATT connect did not complete", connect_error_message(radio)
  end

  def test_the_scan_gets_15_seconds
    asked = []
    @radio.define_singleton_method(:connect_and_discover) { |timeout_ms| asked << timeout_ms; super(timeout_ms) }
    @central.connect
    assert_equal [15_000], asked
  end

  def test_half_of_the_drb_pair_is_not_enough
    gatt = StackChan::Controller::Gatt
    [gatt.drb_rx_uuid, gatt.drb_tx_uuid].each do |missing|
      services = gatt_services
      services[0][:characteristics].reject! { |c| c[:uuid128] == missing }
      assert_true connect_error_message(FakeRadio.new(services: services)).start_with?("dRuby pair not found; ")
    end
  end

  def test_a_connect_that_fails_ends_the_connection_before_it
    @radio.advertising = false
    assert_equal "no StackChan advertiser found", connect_error_of(@central)
    assert_false @central.connected?
  end

  def test_a_robot_that_never_says_its_version_is_let_go
    central = build_central(FakeRadio.new(services: gatt_services))
    assert_equal "the robot did not say its version", connect_error_of(central)
    assert_false central.connected?
  end

  def test_nothing_is_built_for_a_robot_that_is_not_connected
    asked = 0
    central = build_central(FakeRadio.new(services: gatt_services))
    assert_raise(StackChan::Controller::ConnectionError) { central.send { |_b| asked += 1 } }
    assert_equal 0, asked
  end

  def test_send_gives_the_central_back
    assert_true @central.send { |b| b.face(:joy) }.equal?(@central)
    assert_true @central.connect.equal?(@central)
  end

  def test_a_link_that_drops_forgets_the_last_detail_and_says_that_it_was_lost
    @central.send { |b| b.selftest }
    @radio.drop_link(event: true)
    @central.drain
    assert_nil @central.last_detail_frame
    message = nil
    begin
      @central.remote
    rescue StackChan::Controller::ConnectionError => e
      message = e.message
    end
    assert_equal "link lost", message
  end

  def test_chunks_leave_20_ms_apart
    sleep_ms 20
    FakeClock.sleeps.clear
    @central.send_chunk("a")
    @central.send_chunk("b")
    FakeClock.reset(FakeClock.now + 19)
    @central.send_chunk("c")
    assert_equal [1], FakeClock.sleeps
    FakeClock.reset(FakeClock.now + 20)
    @central.send_chunk("d")
    assert_equal [], FakeClock.sleeps
  end
end
