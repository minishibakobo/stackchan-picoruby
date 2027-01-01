module StackChan
  class Controller
    class Central
      CONNECT_TIMEOUT_MS        = 15_000
      POLLING_UNIT_MS           = 20
      ACK_TIMEOUT_MS            = 3_000
      SUBSCRIBE_SETTLE_MS       = 200
      SUBSCRIBE_ENABLE          = "\x01\x00"
      DRB_URI                   = "drbble://stackchan"

      attr_reader   :last_detail_frame, :robot_version, :robot_commit

      def initialize(name_prefix: "StackChan", radio: nil, log_fn: nil)
        @name_prefix        = name_prefix
        @radio              = radio || Radio.new(name_prefix: name_prefix)
        @radio.on_notification = ->(handle, value) { handle_notification(handle, value) }
        @radio.on_disconnect   = -> { link_lost }
        @log_fn             = log_fn   || ->(line) { $stderr.write(line + "\n"); $stderr.flush }
        @drb_rx_handle      = nil
        @drb_tx_handle      = nil
        @drb_cccd_handle    = nil
        @drb_inbox          = []
        @drb_sent_at        = nil
        @connected          = false
        @last_detail_frame  = nil
        @lost               = false
        @robot_version      = nil
        @robot_commit       = nil
      end

      def connected?
        @connected
      end

      def lost?
        @lost
      end

      def link_lost
        reset_link
        @lost = true
      end

      def reset_link
        @connected         = false
        @drb_inbox.clear
        @drb_sent_at       = nil
        @last_detail_frame = nil
        @drb_rx_handle     = nil
        @drb_tx_handle     = nil
        @drb_cccd_handle   = nil
      end

      def connect
        reset_link
        @radio.connect_and_discover(CONNECT_TIMEOUT_MS)
        @lost = false
        unless @radio.target
          raise ConnectionError, "no #{@name_prefix} advertiser found"
        end
        if @radio.conn_handle == BLE::HCI_CON_HANDLE_INVALID
          raise ConnectionError, "GATT connect did not complete"
        end
        resolve_handles
        subscribe_tx
        raise_if_lost
        @connected = true
        meet
        self
      end

      def send
        raise ConnectionError, "not connected" unless @connected
        b = SendBuilder.new
        yield b
        b.to_frames.each { |frame| command(frame) }
        self
      end

      def keepalive
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.touches }
      end

      def stream_open(text = nil)
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.stream_open(text) }
      end

      def stream_push(bytes)
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.stream_push(bytes) }
      end

      def stream_finish
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.stream_finish }
      end

      def sounding?
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.sounding }
      end

      def amp_volume(db)
        raise ConnectionError, "not connected" unless @connected
        remote_call { remote.amp_volume(db) }
      end

      def drain
        while @radio.pop_and_dispatch
        end
      end

      def remote
        drain
        raise_if_lost
        raise ConnectionError, "not connected" unless @connected
        @drb_inbox.clear
        DRbBle.register(DRB_URI, self, timeout_ms: ACK_TIMEOUT_MS)
        DRb::DRbObject.new_with_uri(DRB_URI)
      end

      def call_front(msg, args)
        remote
        DRb.send_message(DRB_URI, nil, msg, args)
      end

      def send_chunk(bytes)
        raise ConnectionError, "not connected" unless @connected
        if @drb_sent_at
          wait = POLLING_UNIT_MS - (Machine.board_millis - @drb_sent_at)
          sleep_ms(wait) if wait > 0
        end
        @radio.write_value_of_characteristic_without_response(@radio.conn_handle, @drb_rx_handle, bytes)
        @drb_sent_at = Machine.board_millis
      end

      def poll
        drain
        raise_if_lost
        @drb_inbox.shift
      end

      private

      def meet
        said = about.to_s
        words = said.byteslice(said.index(":").to_i + 1, said.bytesize).to_s.chomp.delete_suffix(">").split(",")
        told = {}
        words.each do |pair|
          name, value = pair.split(":", 2)
          told[name] = value
        end
        @robot_version = told["version"]
        @robot_commit = told["commit"]
        return if @robot_version == VERSION
        reset_link
        raise OtherVersion, "robotの版は#{@robot_version || '分からない（版を答えない古い物）'}、こちらの版は#{VERSION}。版が違うのでつながない。robotとappに同じ版を入れる"
      end

      def about
        call = remote_call { call_front(:about, []) }
        call[0]
      rescue DeviceError
        nil
      rescue TimeoutError
        reset_link
        raise ConnectionError, "the robot did not say its version"
      end

      def raise_if_lost
        raise ConnectionError, "link lost" if @lost
      end

      def polls_for(ms)
        (ms + POLLING_UNIT_MS - 1) / POLLING_UNIT_MS
      end

      def resolve_handles
        services = @radio.services
        drb_rx = Gatt.find_characteristic(services, Gatt.drb_rx_uuid)
        drb_tx = Gatt.find_characteristic(services, Gatt.drb_tx_uuid)
        raise ConnectionError, "dRuby pair not found; #{Gatt.describe_services(services)}" unless drb_rx && drb_tx
        @drb_rx_handle   = drb_rx[:value_handle]
        @drb_tx_handle   = drb_tx[:value_handle]
        @drb_cccd_handle = Gatt.cccd_handle(drb_tx)
        raise ConnectionError, "dRuby TX CCCD not found; discovery did not finish; #{Gatt.describe_services(services)}" unless @drb_cccd_handle
      end

      def subscribe_tx
        @radio.write_characteristic_descriptor_using_descriptor_handle(@radio.conn_handle, @drb_cccd_handle, SUBSCRIBE_ENABLE)
        settle(SUBSCRIBE_SETTLE_MS)
      end

      def settle(ms)
        polls_for(ms).times do
          drain
          sleep_ms(POLLING_UNIT_MS)
        end
      end

      def handle_notification(handle, value)
        @drb_inbox << value if handle == @drb_tx_handle
      end

      def command(frame)
        lines = remote_call { remote.command(frame) }
        @last_detail_frame = lines[1]
        raise DeviceError, "device rejected #{frame.inspect}" if lines[0] == "?\n"
      end

      def remote_call
        yield
      rescue ConnectionError, TimeoutError => e
        raise e
      rescue DRb::DRbConnError => e
        raise TimeoutError, e.message
      rescue => e
        raise DeviceError, "#{e.class}: #{e.message}"
      end
    end
  end
end
