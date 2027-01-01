import SwiftUI
import WatchKit

struct AppAction: Identifiable {
    let name: String
    let label: String
    var id: String { name }

    static func parse(_ listing: String) -> [AppAction] {
        listing.split(separator: "\n").compactMap { line in
            let parts = line.split(separator: "\t", maxSplits: 1).map(String.init)
            guard parts.count == 2, parts[0] != "connect", parts[0] != "status", !parts[0].hasPrefix("auto_") else { return nil }
            return AppAction(name: parts[0], label: parts[1])
        }
    }
}

final class AutoSessionDelegate: NSObject, WKExtendedRuntimeSessionDelegate {
    var onEnd: ((WKExtendedRuntimeSession, String) -> Void)?

    func extendedRuntimeSession(_ extendedRuntimeSession: WKExtendedRuntimeSession,
                                didInvalidateWith reason: WKExtendedRuntimeSessionInvalidationReason,
                                error: Error?) {
        let text: String
        switch reason {
        case .expired: text = "デモ終了: 時間切れ"
        case .resignedFrontmost: text = "デモ終了: 前面を離れた"
        case .suppressedBySystem: text = "デモ終了: システムが停止"
        case .sessionInProgress: text = "デモ終了: 別のセッションが実行中"
        case .error: text = "デモ終了: \(error?.localizedDescription ?? "エラー")"
        default: text = "デモ終了"
        }
        DispatchQueue.main.async { self.onEnd?(extendedRuntimeSession, text) }
    }

    func extendedRuntimeSessionDidStart(_ extendedRuntimeSession: WKExtendedRuntimeSession) {}

    func extendedRuntimeSessionWillExpire(_ extendedRuntimeSession: WKExtendedRuntimeSession) {
        DispatchQueue.main.async { self.onEnd?(extendedRuntimeSession, "デモ終了: 時間切れ") }
    }
}

struct ContentView: View {
    @State private var status: String = "Starting VM…"
    @State private var actions: [AppAction] = []
    @State private var auto: Bool = false
    @State private var autoTask: Task<Void, Never>?
    @State private var session: WKExtendedRuntimeSession?
    @State private var sessionDelegate = AutoSessionDelegate()
    @State private var stopReason: String?

    var body: some View {
        List {
            Button(action: toggleAuto) {
                Text(auto ? "デモをとめる" : "デモをはじめる")
            }
            .tint(auto ? .orange : nil)

            ForEach(actions) { action in
                Button(action.label) { send(action.name) }
            }

            Text(status)
                .font(.caption2)
                .foregroundStyle(.secondary)
        }
        .onAppear { boot() }
    }

    private func boot() {
        guard let url = Bundle.main.url(forResource: "app", withExtension: "rb"),
              let src = try? String(contentsOf: url, encoding: .utf8) else {
            status = "could not read app.rb"
            return
        }
        VMExecutor.shared.start(bootSource: src) { result in
            self.status = result
            VMExecutor.shared.callNow("actions", "list") { listing in
                self.actions = AppAction.parse(listing)
            }
            if let batch = UserDefaults.standard.string(forKey: "StackchanBatch") {
                VMExecutor.shared.runBatch(batch)
            }
        }
    }

    private func lastLine(_ output: String) -> String {
        output.split(separator: "\n", omittingEmptySubsequences: true).last.map(String.init) ?? "no reply"
    }

    private func send(_ name: String) {
        status = "\(name)…"
        VMExecutor.shared.call(name, "") { result in
            self.status = self.lastLine(result)
        }
    }

    private func callVM(_ name: String) async -> String {
        await withCheckedContinuation { continuation in
            VMExecutor.shared.call(name, "") { continuation.resume(returning: $0) }
        }
    }

    private func toggleAuto() {
        if auto {
            endAuto(nil)
            return
        }
        let newSession = WKExtendedRuntimeSession()
        sessionDelegate.onEnd = { ended, reason in
            if ended === self.session { self.endAuto(reason) }
        }
        newSession.delegate = sessionDelegate
        session = newSession
        stopReason = nil
        auto = true
        status = "デモ中"
        newSession.start()
        autoTask = Task { await autoLoop() }
    }

    private func endAuto(_ reason: String?) {
        autoTask?.cancel()
        if let ended = session {
            session = nil
            if ended.state == .running { ended.invalidate() }
        }
        if let reason { stopReason = reason }
    }

    private func autoLoop() async {
        _ = await callVM("auto_start")
        while !Task.isCancelled {
            let result = await callVM("auto_step")
            status = lastLine(result)
            let failed = result.split(separator: "\n").contains { $0.hasPrefix("busy:") || $0.hasPrefix("error:") }
            try? await Task.sleep(for: .seconds(failed ? 3 : 1.5))
        }
        _ = await callVM("auto_stop")
        status = stopReason ?? "デモ終了"
        auto = false
    }
}
