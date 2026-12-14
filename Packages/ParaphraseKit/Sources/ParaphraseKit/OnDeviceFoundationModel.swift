import Foundation
import FoundationModels

/// The adapter over Apple's `SystemLanguageModel`. Only the on-device model is reachable from
/// here, with the default guardrails.
@available(macOS 27, *)
struct FoundationOnDeviceModel: OnDeviceModel {
    private let model = SystemLanguageModel(useCase: .general, guardrails: .default)

    var availability: OnDeviceAvailability {
        switch model.availability {
        case .available:
            return .available
        case .unavailable(let reason):
            switch reason {
            case .deviceNotEligible: return .unavailable(.deviceNotEligible)
            case .appleIntelligenceNotEnabled: return .unavailable(.appleIntelligenceNotEnabled)
            case .modelNotReady: return .unavailable(.modelNotReady)
            @unknown default: return .unavailable(.modelNotReady)
            }
        @unknown default:
            return .unavailable(.modelNotReady)
        }
    }

    var contextSize: Int { model.contextSize }

    func supportsLocale(identifier: String) -> Bool {
        model.supportsLocale(Locale(identifier: identifier))
    }

    func streamResponse(_ request: OnDeviceRequest) -> AsyncThrowingStream<OnDeviceSnapshot, Error>
    {
        let model = self.model
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    // A new session per request: no history carries over.
                    let session = LanguageModelSession(
                        model: model, tools: [], instructions: request.instructions)
                    let options = GenerationOptions(
                        samplingMode: .random(
                            probabilityThreshold: request.probabilityThreshold,
                            seed: request.seed),
                        temperature: request.temperature,
                        maximumResponseTokens: request.maximumResponseTokens)
                    for try await snapshot in session.streamResponse(
                        to: request.prompt, options: options)
                    {
                        continuation.yield(
                            OnDeviceSnapshot(
                                content: snapshot.content,
                                outputTokens: snapshot.usage.output.totalTokenCount))
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }
}

/// Maps the framework's errors, which only exist on macOS 27 and later.
@available(macOS 27, *)
func mapLanguageModelError(_ error: LanguageModelError) -> ParaphraseError? {
    switch error {
    case .guardrailViolation: return .guardrailViolation
    case .refusal: return .refusal
    case .unsupportedLanguageOrLocale(let detail):
        return .unsupportedLanguage(languageCode: detail.languageCode.identifier)
    case .rateLimited:
        return .requestFailed(status: nil, message: "Apple's model is busy. Try again in a moment.")
    case .timeout:
        return .requestFailed(status: nil, message: "Apple's model took too long to answer.")
    default: return nil
    }
}

@available(macOS 27, *)
func isContextSizeExceeded(_ error: LanguageModelError) -> Bool {
    if case .contextSizeExceeded = error { return true }
    return false
}
