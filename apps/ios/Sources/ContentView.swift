import SwiftUI

struct AppAction: Identifiable {
    static let placedActions = ["tell", "play", "stop"]

    let name: String
    let label: String
    var id: String { name }

    static func parse(_ listing: String) -> [AppAction] {
        listing.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] != "connect", !placedActions.contains(parts[0]), !parts[0].hasPrefix("auto_"), !parts[0].hasPrefix("react_") else { return nil }
            return AppAction(name: parts[0], label: parts[1])
        }
    }
}

struct ContentView: View {
    @State private var output: String = "Starting VM…"
    @State private var connected: Bool = false
    @State private var busy: Bool = false
    @State private var connectFailed: Bool = false
    @State private var text: String = "ぼくスタックチャン、かわいいよ"
    @State private var actions: [AppAction] = []
    @State private var mode: String?
    @State private var modeTask: Task<Void, Never>?
    @State private var inFlight: Set<String> = []
    @State private var choosingMusic = false
    @State private var playing = false
    @AppStorage("soundGain") private var soundGain = SoundFile.defaultGain

    private var running: Bool { mode != nil }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if mode == "react" {
                        group("Camera") { CameraPanel() }
                    }
                    if running {
                        group("Output") { outputView }
                    }

                    group("Text") {
                        VStack(spacing: 8) {
                            TextField("Subtitle / Speak", text: $text)
                                .textFieldStyle(.roundedBorder)
                            Button("Speak") { send("tell", text) }
                                .buttonStyle(.glass)
                                .disabled(!inFlight.isEmpty || running || text.isEmpty)
                        }
                    }

                    group("Speaker") {
                        HStack {
                            Button("Play a file…") { choosingMusic = true }
                                .buttonStyle(.glass)
                                .disabled(playing || running)
                            Button("Stop") { stop() }
                                .buttonStyle(.glass)
                                .disabled(!playing)
                        }
                        HStack {
                            Text("Sound gain \(soundGain, specifier: "%.3f")")
                                .font(.caption)
                            Slider(value: $soundGain, in: 0...1, step: 0.005)
                        }
                    }

                    group("Actions") {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 96))], alignment: .leading, spacing: 8) {
                            ForEach(actions) { action in
                                Button(action.label) { send(action.name, text) }
                                    .buttonStyle(.glass)
                                    .disabled(running || inFlight.contains(action.name))
                            }
                        }
                    }

                    if !running {
                        group("Output") { outputView }
                    }
                }
                .padding()
            }
            .navigationTitle("Stack-chan")
            .navigationSubtitle(statusText)
            .toolbar {
                ToolbarItem(placement: .bottomBar) {
                    Button(connected ? "Connected" : "Connect") {
                        connect()
                    }
                    .buttonStyle(.glassProminent)
                    .tint(statusColor)
                    .disabled(busy)
                }
                ToolbarItem(placement: .bottomBar) { modeButton("auto", "Auto") }
                ToolbarItem(placement: .bottomBar) { modeButton("react", "React") }
            }
        }
        .fileImporter(isPresented: $choosingMusic, allowedContentTypes: [.audio]) { choice in
            if case .success(let url) = choice { play(url) }
        }
        .onAppear { boot() }
    }

    private func modeButton(_ name: String, _ label: String) -> some View {
        Button(mode == name ? "\(label) ON" : label) {
            toggle(name)
        }
        .buttonStyle(.glass)
        .tint(mode == name ? .orange : .accentColor)
        .disabled(running && mode != name)
    }

    private var outputView: some View {
        Text(output.isEmpty ? "—" : output)
            .font(.system(.caption, design: .monospaced))
            .frame(maxWidth: .infinity, alignment: .leading)
            .textSelection(.enabled)
            .padding()
            .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 20))
    }

    @ViewBuilder
    private func group<Content: View>(_ title: String,
                                      @ViewBuilder _ content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title).font(.subheadline).bold()
            content()
        }
    }

    private func boot() {
        guard let url = Bundle.main.url(forResource: "app", withExtension: "rb"),
              let src = try? String(contentsOf: url, encoding: .utf8) else {
            output = "(could not read bundled app.rb)"
            return
        }
        VMExecutor.shared.start(bootSource: src) { result in
            DispatchQueue.main.async {
                self.output = result
                VMExecutor.shared.callNow("actions", "list") { listing in
                    self.actions = AppAction.parse(listing)
                }
                if let batch = UserDefaults.standard.string(forKey: "StackchanBatch") {
                    VMExecutor.shared.runBatch(batch)
                }
                if let steps = UserDefaults.standard.string(forKey: "StackchanPress") {
                    Task { await self.press(steps) }
                }
            }
        }
    }

    private var statusText: String {
        if busy { return "scanning…" }
        if connected { return "connected" }
        if connectFailed { return "connect failed — see Output" }
        return "not connected"
    }

    private var statusColor: Color {
        if connected { return .green }
        if connectFailed && !busy { return .red }
        return .accentColor
    }

    private func connect() {
        busy = true
        connectFailed = false
        output = "Scanning for Stack-chan…"
        VMExecutor.shared.call("connect", "") { result in
            self.output = result.isEmpty ? "(no output)" : result
            self.connected = result.contains("Connected; dRuby pair bound")
            self.connectFailed = !self.connected
            self.busy = false
        }
    }

    private func press(_ steps: String) async {
        try? FileManager.default.removeItem(at: pressLog)
        for step in steps.split(separator: ";") {
            let parts = step.split(separator: " ", maxSplits: 1).map(String.init)
            let arg = parts.count > 1 ? parts[1] : ""
            record("press \(step)")
            switch parts[0] {
            case "connect":
                connect()
                while busy { try? await Task.sleep(for: .milliseconds(100)) }
            case "wait":
                try? await Task.sleep(for: .seconds(Double(arg) ?? 0))
            case "music":
                play(URL.documentsDirectory.appendingPathComponent(arg))
            case "stop":
                stop()
            default:
                text = arg
                send(parts[0], arg)
            }
        }
        record("press end")
    }

    private var pressLog: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("press.log")
    }

    private func record(_ line: String) {
        guard UserDefaults.standard.string(forKey: "StackchanPress") != nil else { return }
        let data = Data(String(format: "%.3f %@\n", Date().timeIntervalSince1970, line).utf8)
        if let handle = try? FileHandle(forWritingTo: pressLog) {
            handle.seekToEndOfFile()
            handle.write(data)
            try? handle.close()
        } else {
            try? data.write(to: pressLog)
        }
    }

    private func send(_ method: String, _ arg: String) {
        inFlight.insert(method)
        record("call \(method) \(arg)")
        VMExecutor.shared.call(method, arg) { result in
            self.record("done \(method) \(result.split(separator: "\n").joined(separator: " | "))")
            self.output = result.isEmpty ? "(no output)" : result
            Task {
                await self.answerWhatWasHeard(result)
                _ = self.inFlight.remove(method)
            }
        }
    }

    private func answerWhatWasHeard(_ result: String) async {
        guard let line = result.split(separator: "\n").first(where: { $0.hasPrefix("heard=") }) else { return }
        let sound = URL(fileURLWithPath: String(line.dropFirst("heard=".count)))
        defer { try? FileManager.default.removeItem(at: sound) }
        do {
            let words = try await Transcriber.text(of: sound)
            record("heard \(words)")
            text = words
            if words.isEmpty { output = "no words in what was said" } else { send("chat", words) }
        } catch {
            output = "error: \(error.localizedDescription)"
            record(output)
        }
    }

    private func callVM(_ method: String, _ arg: String) async -> String {
        record("call \(method) \(arg)")
        let result = await withCheckedContinuation { continuation in
            VMExecutor.shared.call(method, arg) { continuation.resume(returning: $0) }
        }
        record("done \(method) \(result.split(separator: "\n").joined(separator: " | "))")
        return result
    }

    private func toggle(_ name: String) {
        if mode == name {
            modeTask?.cancel()
            return
        }
        guard mode == nil else { return }
        mode = name
        UIApplication.shared.isIdleTimerDisabled = true
        modeTask = Task { await loop(name) }
    }

    private func loop(_ name: String) async {
        output = await callVM("\(name)_start", "")
        while !Task.isCancelled {
            let result = await callVM("\(name)_step", "")
            output = result.isEmpty ? "(no output)" : result
            let failed = result.split(separator: "\n").contains { $0.hasPrefix("busy:") || $0.hasPrefix("error:") }
            try? await Task.sleep(for: .seconds(failed ? 3 : 1.5))
        }
        output = await callVM("\(name)_stop", "")
        UIApplication.shared.isIdleTimerDisabled = false
        mode = nil
    }

    private func play(_ url: URL) {
        playing = true
        output = "Playing \(url.lastPathComponent)…"
        let gain = Float(soundGain)
        Task {
            defer { playing = false }
            do {
                let sound = try await Task.detached { try SoundFile.muLaw(of: url, gain: gain) }.value
                defer { try? FileManager.default.removeItem(at: sound) }
                output = await callVM("play", "\(sound.path) \(url.deletingPathExtension().lastPathComponent)")
            } catch {
                output = "error: \(error.localizedDescription)"
                record("done music \(output)")
            }
        }
    }

    private func stop() {
        Task { _ = await callVM("stop", "") }
    }
}
