import Foundation
import FoundationModels

@Generable
struct GeneratedReply {
    @Guide(description: "Only the visible reply words. Do not include stage directions.")
    var text: String
    @Guide(description: "neutral, warm, amused, dry, serious, reassuring, concerned, surprised, or frustrated")
    var emotion: String
    var intensity: Double
    var pace: Double
    var pauseMs: Int
    var emphasis: [String]
}

struct AppleLocalProvider: ReasoningProvider {
    func reply(context: String) async throws -> Reply {
        // Explicit on-device model. No Private Cloud Compute object or remote fallback.
        let model = SystemLanguageModel.default
        guard case .available = model.availability else {
            throw BrainError.unavailable(String(describing: model.availability))
        }
        let session = LanguageModelSession(model: model, instructions: AgentPolicy.instructions)
        try Task.checkCancellation()
        let response = try await session.respond(to: Prompt(context), generating: GeneratedReply.self)
        try Task.checkCancellation()
        let r = response.content
        return Reply(text: r.text, delivery: Prosody(emotion: r.emotion, intensity: r.intensity, pace: r.pace, pauseMs: r.pauseMs, emphasis: r.emphasis))
    }
}
