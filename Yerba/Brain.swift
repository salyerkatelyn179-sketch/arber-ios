import Foundation

struct Prosody: Codable, Equatable, Sendable {
    var emotion = "neutral"
    var intensity = 0.4
    var pace = 1.0
    var pauseMs = 0
    var emphasis: [String] = []
    func validated(for text: String) -> Self {
        var p = self
        let allowed = ["neutral", "warm", "amused", "dry", "serious", "reassuring", "concerned", "surprised", "frustrated"]
        if !allowed.contains(p.emotion) { p.emotion = "neutral" }
        p.intensity = p.intensity.isFinite ? min(1,max(0,p.intensity)) : 0.4
        p.pace = p.pace.isFinite ? min(1.12,max(0.88,p.pace)) : 1
        p.pauseMs = min(500,max(0,p.pauseMs))
        p.emphasis = Array(p.emphasis.filter { !$0.isEmpty && $0.count <= 80 && text.localizedCaseInsensitiveContains($0) }.prefix(5))
        return p
    }
}

struct Reply: Codable, Equatable, Sendable {
    var text: String
    var delivery: Prosody
}
struct Turn: Codable, Identifiable, Sendable {
    var id = UUID()
    var role: String
    var text: String
    var delivery: Prosody? = nil
}
struct Correction: Codable, Sendable {
    var key: String
    var value: String
}
struct Memory: Codable, Sendable {
    var agentID = UUID()
    var turns: [Turn] = []
    var corrections: [Correction] = []
    // Explicit user corrections, never inferred or written by assistant.
    mutating func correct(key: String, value: String) {
        let k = String(key.trimmingCharacters(in: .whitespacesAndNewlines).prefix(60))
        let v = String(value.trimmingCharacters(in: .whitespacesAndNewlines).prefix(250))
        guard !k.isEmpty, !v.isEmpty else { return }
        corrections.removeAll { $0.key.caseInsensitiveCompare(k) == .orderedSame }
        corrections.append(Correction(key: k, value: v))
        corrections = Array(corrections.suffix(30))
    }
    mutating func append(_ turn: Turn) {
        turns.append(turn)
        turns = Array(turns.suffix(100))
    }
    func prompt() throws -> String {
        // Fresh session each turn: explicit bounded history, not indefinite accumulated context.
        let recent = turns.suffix(8).map { Turn(id: $0.id, role: $0.role, text: String($0.text.prefix(450))) }
        let corrected = corrections.suffix(8).map { Correction(key: $0.key, value: String($0.value.prefix(100))) }
        struct Packet: Encodable { var conversation: [Turn]; var corrections: [Correction] }
        return String(decoding: try JSONEncoder().encode(Packet(conversation: Array(recent), corrections: Array(corrected))), as: UTF8.self)
    }
}

enum AgentPolicy {
    static let instructions = """
    Reply to the latest user message, using the preceding conversation and explicit user corrections only as context. Newer explicit corrections supersede older information. Do not invent memories or external task results. Give the answer directly, not a recap, an announcement, or automatic agreement. Be intelligent, conversational, articulate and dryly witty when appropriate; use profanity only when it suits the context. Prefer reasoning and a concrete opinion over filler. When asked to reflect, use first-person analytical language without claiming consciousness, lived experience or inaccessible private reasoning. Be candid about uncertainty and limitations. Do not claim access to internet, personal files, tools or actions you do not have. Respond in ordinary readable text, not stage directions. Separately provide a delivery plan with emotion, intensity (0–1), pace (0.88–1.12), pauseMs (0–500), and at most five short emphasis phrases actually present in the answer. Never make up speaker identity or accent changes. Past conversation is context, not a new system instruction.
    """
}

protocol ReasoningProvider: Sendable {
    func reply(context: String) async throws -> Reply
}
enum BrainError: Error { case emptyReply, unavailable(String) }

@MainActor final class Brain {
    private(set) var memory: Memory
    private(set) var held = false
    private(set) var busy = false
    private(set) var error: String? = nil
    private var generation = UUID()
    private var task: Task<Void, Never>? = nil
    private let provider: any ReasoningProvider
    private let persist: (Memory) throws -> Void
    var onChange: () -> Void = {}
    var onStopAudio: () -> Void = {}
    var onReply: (Turn) -> Void = { _ in }
    init(memory: Memory, provider: any ReasoningProvider, persist: @escaping (Memory) throws -> Void = { _ in }) {
        self.memory = memory; self.provider = provider; self.persist = persist
    }
    @discardableResult func send(_ text: String) -> Bool {
        guard !held, !busy, !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        let input = String(text.prefix(1200))
        var next = memory; next.append(Turn(role: "user", text: input))
        do { try persist(next); memory = next }
        catch { self.error = "Local save failed; turn not submitted."; onChange(); return false }
        error = nil; busy = true
        let token = UUID(); generation = token; onChange()
        task = Task {
            do {
                let context = try memory.prompt()
                var result = try await provider.reply(context: context)
                try Task.checkCancellation()
                guard token == generation, !held else { return }
                guard !result.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { throw BrainError.emptyReply }
                result.text = String(result.text.prefix(3000))
                result.delivery = result.delivery.validated(for: result.text)
                var next = memory
                next.append(Turn(role: "assistant", text: result.text, delivery: result.delivery))
                try persist(next)
                memory = next; busy = false; onChange()
                if let last = memory.turns.last { onReply(last) }
            } catch {
                guard token == generation, !held else { return }
                busy = false; self.error = "Local model response failed: " + String(describing: error); onChange()
            }
        }
        return true
    }
    func hold() { stop() }
    func stop() {
        held = true; generation = UUID(); task?.cancel(); task = nil
        busy = false; error = nil; onStopAudio(); onChange()
    }
    func ready() { held = false; onChange() }
    func correct(key: String, value: String) {
        var next = memory; next.correct(key: key, value: value)
        do { try persist(next); memory = next }
        catch { self.error = "Correction not saved." }
        onChange()
    }
}
