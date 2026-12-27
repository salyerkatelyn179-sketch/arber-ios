import Foundation
import AVFoundation

/// Posts reply text to the user's Yerba voice server and plays the audio.
/// Endpoint contract (from Yerba Talk extension): POST JSON {"text": ...}
/// -> audio bytes (audio/mpeg). Long text is chunked at ~1500 chars.
@MainActor final class YerbaTTS: NSObject, AVAudioPlayerDelegate {
    static let endpoint = URL(string: "https://jasminexotwodovo--arbor-voice-agent-serve.us-east.modal.run/api/speak")!
    var onState: (String) -> Void = { _ in }   // "generating" | "speaking" | "ready" | "error:..."
    private var player: AVAudioPlayer?
    private var queue: [Data] = []
    private var task: Task<Void, Never>?

    func speak(_ text: String) {
        stop()
        let parts = Self.chunks(text)
        guard !parts.isEmpty else { return }
        task = Task {
            do {
                try AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
                try AVAudioSession.sharedInstance().setActive(true)
                for part in parts {
                    try Task.checkCancellation()
                    onState("generating")
                    var req = URLRequest(url: Self.endpoint, timeoutInterval: 120)
                    req.httpMethod = "POST"
                    req.setValue("application/json", forHTTPHeaderField: "Content-Type")
                    req.httpBody = try JSONSerialization.data(withJSONObject: ["text": part])
                    let (data, resp) = try await URLSession.shared.data(for: req)
                    guard (resp as? HTTPURLResponse)?.statusCode == 200, !data.isEmpty else {
                        throw NSError(domain: "YerbaTTS", code: (resp as? HTTPURLResponse)?.statusCode ?? -1,
                                      userInfo: [NSLocalizedDescriptionKey: "Yerba voice server error"])
                    }
                    queue.append(data)
                    if player == nil || player?.isPlaying == false { playNext() }
                }
            } catch is CancellationError {
                // interrupted on purpose
            } catch {
                onState("error:" + error.localizedDescription)
            }
        }
    }

    private func playNext() {
        guard !queue.isEmpty else { onState("ready"); return }
        let data = queue.removeFirst()
        do {
            player = try AVAudioPlayer(data: data)
            player?.delegate = self
            player?.prepareToPlay()
            onState("speaking")
            player?.play()
        } catch {
            onState("error:" + error.localizedDescription)
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in self.playNext() }
    }

    func stop() {
        task?.cancel(); task = nil
        queue.removeAll()
        player?.stop(); player = nil
    }

    static func chunks(_ text: String, max: Int = 1500) -> [String] {
        var out: [String] = []
        var rest = text.trimmingCharacters(in: .whitespacesAndNewlines)
        while rest.count > max {
            let limit = rest.index(rest.startIndex, offsetBy: max)
            let window = rest[..<limit]
            var cut = window.range(of: ". ", options: .backwards)?.upperBound
            if cut == nil || rest.distance(from: rest.startIndex, to: cut!) < max * 2 / 5 {
                cut = window.range(of: " ", options: .backwards)?.upperBound
            }
            let end = cut ?? limit
            out.append(String(rest[..<end]).trimmingCharacters(in: .whitespaces))
            rest = String(rest[end...]).trimmingCharacters(in: .whitespaces)
        }
        if !rest.isEmpty { out.append(rest) }
        return out
    }
}
