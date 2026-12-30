import Foundation

@MainActor
final class Recogniser {
    static let shared = Recogniser()

    private let folder = URL(fileURLWithPath: NSTemporaryDirectory())
    private var watching = false

    private init() {}

    func start(onWords: @escaping (String) -> Void) {
        guard !watching else { return }
        watching = true
        for left in heard() { try? FileManager.default.removeItem(at: left) }
        Task {
            while true {
                for sound in heard() where sound.pathExtension == "wav" { await answer(sound, onWords) }
                try? await Task.sleep(for: .milliseconds(200))
            }
        }
    }

    private func heard() -> [URL] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.lastPathComponent.hasPrefix("heard-") }
    }

    private func answer(_ sound: URL, _ onWords: (String) -> Void) async {
        let answered = sound.deletingPathExtension().appendingPathExtension("txt")
        guard !FileManager.default.fileExists(atPath: answered.path) else { return }
        var words = ""
        do {
            words = try await Transcriber.text(of: sound)
            onWords("heard: \(words)")
        } catch {
            onWords("error: \(error.localizedDescription)")
        }
        guard FileManager.default.fileExists(atPath: sound.path) else { return }
        try? Data(words.utf8).write(to: answered, options: .atomic)
    }
}
