import AVFoundation

enum SoundFile {
    static let rate = 8000.0
    static let block: AVAudioFrameCount = 16_384
    static let defaultGain = 0.07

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
                    muLaw(Int16(max(-1, min(1, samples[i] * gain)) * 32767))
                }
                try handle.write(contentsOf: Data(bytes))
            }
            if status == .endOfStream { return sound }
        }
    }

    static func muLaw(_ sample: Int16) -> UInt8 {
        let bias: Int32 = 0x84
        let clip: Int32 = 32635
        var s = Int32(sample)
        let sign: UInt8 = s < 0 ? 0x80 : 0x00
        if s < 0 { s = -s }
        if s > clip { s = clip }
        s += bias
        var exponent: Int32 = 7
        var mask: Int32 = 0x4000
        while exponent > 0 && (s & mask) == 0 {
            exponent -= 1
            mask >>= 1
        }
        let mantissa = UInt8((s >> (exponent + 3)) & 0x0f)
        return ~(sign | (UInt8(exponent) << 4) | mantissa)
    }
}
