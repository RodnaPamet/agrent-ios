import AVFoundation

/// The short tones beside VoiceOver (#913): a high one before the microphone
/// opens, for a spoken «Слушам» would be recorded as the person's first word, and
/// a low one when it closed before they had finished.
///
/// Made here rather than one of the phone's own sounds, which the silent switch
/// turns off: somebody who does not see the screen has nothing else to go by.
enum ListeningTone: Double, Sendable {
    /// In hertz.
    case opened = 880
    case closed = 440

    /// Shorter than what counts as a word (`SpeechEnd.aWord`).
    static let lasts = 0.12

    @MainActor
    func play() async {
        let session = AVAudioSession.sharedInstance()
        try? session.setCategory(.playback, mode: .default, options: [.duckOthers])
        try? session.setActive(true)
        guard let player = try? AVAudioPlayer(data: sound()), player.play() else { return }
        // To its end, and the room's echo after it.
        try? await Task.sleep(for: .milliseconds(300))
        player.stop()
    }

    /// One note as a WAV file: 16 bits, one channel, faded at both ends.
    func sound() -> Data {
        let rate = 22_050
        let count = Int(Double(rate) * Self.lasts)
        var file = Data()
        func number<T: FixedWidthInteger>(_ value: T) {
            withUnsafeBytes(of: value.littleEndian) { file.append(contentsOf: $0) }
        }
        file.append(contentsOf: "RIFF".utf8)
        number(UInt32(36 + count * 2))
        file.append(contentsOf: "WAVEfmt ".utf8)
        number(UInt32(16))
        number(UInt16(1)) // PCM
        number(UInt16(1))
        number(UInt32(rate))
        number(UInt32(rate * 2))
        number(UInt16(2))
        number(UInt16(16))
        file.append(contentsOf: "data".utf8)
        number(UInt32(count * 2))
        for index in 0..<count {
            let edge = min(1, Double(min(index, count - 1 - index)) / 220)
            number(Int16(sin(2 * Double.pi * rawValue * Double(index) / Double(rate)) * edge * 12_000))
        }
        return file
    }
}
