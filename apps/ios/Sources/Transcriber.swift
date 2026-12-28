import AVFoundation
import Speech

enum Transcriber {
    static func text(of file: URL) async throws -> String {
        let transcriber = SpeechTranscriber(locale: Locale(identifier: "ja_JP"), transcriptionOptions: [],
                                            reportingOptions: [], attributeOptions: [])
        if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
            try await request.downloadAndInstall()
        }
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        try await analyzer.start(inputAudioFile: AVAudioFile(forReading: file), finishAfterFile: true)
        var words = AttributedString("")
        for try await result in transcriber.results { words += result.text }
        return String(words.characters)
    }
}
