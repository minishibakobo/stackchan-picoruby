import AVFoundation

enum SoundFile {
    static let rate = 8000.0
    static let block: AVAudioFrameCount = 16_384

    static func muLaw(of url: URL, gain: Float) throws -> URL {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }

        let source = try AVAudioFile(forReading: url)
        guard let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: source.processingFormat, to: format),
              let input = AVAudioPCMBuffer(pcmFormat: source.processingFormat, frameCapacity: block),
              let output = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: block) else {
            throw CocoaError(.fileReadCorruptFile)
        }

        let sound = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).ul")
        FileManager.default.createFile(atPath: sound.path, contents: nil)
        let handle = try FileHandle(forWritingTo: sound)
        defer { try? handle.close() }

        var problem: Error?
        while true {
            var failure: NSError?
            let status = converter.convert(to: output, error: &failure) { _, state in
                do {
                    if source.framePosition < source.length {
                        try source.read(into: input)
                        state.pointee = .haveData
                        return input
                    }
                } catch {
                    problem = error
                }
                state.pointee = .endOfStream
                return nil
            }
            if let error = problem ?? failure { throw error }
            if output.frameLength > 0, let samples = output.floatChannelData?[0] {
                let bytes = (0..<Int(output.frameLength)).map { i in
                    SpeechSynth.muLaw(Int16(max(-1, min(1, samples[i] * gain)) * 32767))
                }
                try handle.write(contentsOf: Data(bytes))
            }
            if status == .endOfStream { return sound }
        }
    }
}
