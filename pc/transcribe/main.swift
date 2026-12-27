import Foundation

guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("usage: transcribe FILE\n".utf8))
    exit(2)
}

do {
    print(try await Transcriber.text(of: URL(fileURLWithPath: CommandLine.arguments[1])))
} catch {
    FileHandle.standardError.write(Data("transcribe: \(error)\n".utf8))
    exit(1)
}
