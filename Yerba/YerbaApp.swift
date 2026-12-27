import SwiftUI

// Local app data only; memory never leaves the phone. The only network call
// is reply text -> the user's own Yerba voice server for TTS.
struct LocalStore {
    let url: URL
    init() {
        url = URL.applicationSupportDirectory
            .appending(path: "YerbaAgent", directoryHint: .isDirectory)
            .appending(path: "memory.json")
    }
    func load() throws -> Memory {
        guard FileManager.default.fileExists(atPath: url.path) else { return Memory() }
        return try JSONDecoder().decode(Memory.self, from: Data(contentsOf: url))
    }
    func save(_ memory: Memory) throws {
        var dir = url.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues(); values.isExcludedFromBackup = true
        try dir.setResourceValues(values)
        try JSONEncoder().encode(memory).write(to: url, options: [.atomic, .completeFileProtection])
    }
}

@MainActor final class ScreenModel: ObservableObject {
    @Published var refresh = 0
    @Published var input = ""
    @Published var orbState = "ready"
    @Published var orbDetail = "Hold the sphere to talk"
    @Published var loadError: String? = nil

    let brain: Brain
    let speech = SpeechInput()
    let tts = YerbaTTS()

    init() {
        let store = LocalStore()
        var loadFailure: String?
        let memory: Memory
        do { memory = try store.load() }
        catch { memory = Memory(); loadFailure = "Could not read saved memory. No changes will be written." }
        brain = Brain(memory: memory, provider: AppleLocalProvider(), persist: { value in
            if loadFailure != nil { throw BrainError.unavailable("Existing storage is unreadable.") }
            try store.save(value)
        })
        loadError = loadFailure
        brain.onChange = { [weak self] in
            guard let self else { return }
            self.refresh += 1
            if self.brain.busy { self.setOrb("generating") }
            else if let e = self.brain.error { self.setOrb("error", e) }
        }
        brain.onStopAudio = { [weak self] in self?.tts.stop() }
        brain.onReply = { [weak self] turn in
            // Speak the reply in the Yerba voice.
            self?.tts.speak(turn.text)
        }
        tts.onState = { [weak self] s in
            guard let self else { return }
            if s.hasPrefix("error:") { self.setOrb("error", String(s.dropFirst(6))) }
            else if s == "ready" { self.setOrb("ready", "Hold the sphere to talk") }
            else { self.setOrb(s) }
        }
        speech.onError = { [weak self] e in self?.setOrb("error", e) }
    }

    func setOrb(_ state: String, _ detail: String = "") {
        orbState = state; orbDetail = detail
    }

    func holdStart() {
        tts.stop()
        Task {
            if await speech.requestPermissions() {
                setOrb("listening")
                speech.start()
            } else {
                setOrb("error", "Mic/speech permission denied — enable in Settings")
            }
        }
    }

    func holdEnd() {
        let heard = speech.stop().trimmingCharacters(in: .whitespacesAndNewlines)
        if heard.isEmpty {
            setOrb("ready", "Heard nothing — try again")
        } else {
            setOrb("generating")
            _ = brain.send(heard)
        }
    }

    func sendTyped() {
        if brain.send(input) { input = ""; setOrb("generating") }
    }
}

@main struct YerbaApp: App {
    @StateObject private var model = ScreenModel()
    var body: some Scene {
        WindowGroup {
            ZStack {
                Color.black.ignoresSafeArea()
                VStack(spacing: 10) {
                    OrbView(state: model.orbState, detail: model.orbDetail,
                            onHoldStart: { model.holdStart() },
                            onHoldEnd: { model.holdEnd() })
                        .frame(maxHeight: .infinity)
                    if let e = model.loadError { Text(e).foregroundStyle(.red).font(.caption) }
                    if !model.speech.transcript.isEmpty {
                        Text(model.speech.transcript)
                            .foregroundStyle(.white.opacity(0.85)).font(.callout)
                            .multilineTextAlignment(.center).padding(.horizontal)
                    }
                    if let last = model.brain.memory.turns.last(where: { $0.role == "assistant" }) {
                        Text(last.text).foregroundStyle(.white.opacity(0.65)).font(.caption)
                            .lineLimit(4).padding(.horizontal)
                    }
                    HStack(spacing: 10) {
                        TextField("Type instead…", text: $model.input, axis: .vertical)
                            .textFieldStyle(.roundedBorder).lineLimit(1...3)
                        Button("Send") { model.sendTyped() }
                            .buttonStyle(.borderedProminent)
                            .disabled(model.brain.held || model.brain.busy || model.loadError != nil)
                        Button(model.brain.held ? "Ready" : "Hold") {
                            if model.brain.held { model.brain.ready(); model.setOrb("ready", "Hold the sphere to talk") }
                            else { model.brain.hold(); model.setOrb("ready", "Held — tap Ready") }
                        }.buttonStyle(.bordered)
                    }.padding(.horizontal).padding(.bottom, 8)
                }
            }
            .preferredColorScheme(.dark)
        }
    }
}
