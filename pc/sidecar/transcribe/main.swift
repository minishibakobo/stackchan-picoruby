import AVFoundation
import Foundation
import Speech

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: transcribe FILE\n".utf8))
    exit(2)
}

do {
    let transcriber = SpeechTranscriber(locale: Locale(identifier: "ja_JP"), transcriptionOptions: [],
                                        reportingOptions: [], attributeOptions: [])
    if let request = try await AssetInventory.assetInstallationRequest(supporting: [transcriber]) {
        try await request.downloadAndInstall()
    }
    let analyzer = SpeechAnalyzer(modules: [transcriber])
    let file = try AVAudioFile(forReading: URL(fileURLWithPath: CommandLine.arguments[1]))
    try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
    var text = AttributedString("")
    for try await result in transcriber.results { text += result.text }
    print(String(text.characters))
} catch {
    FileHandle.standardError.write(Data("transcribe: \(error)\n".utf8))
    exit(1)
}
