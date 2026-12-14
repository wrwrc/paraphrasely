import Foundation

/// Where rewrites come from. The raw values are stored in UserDefaults and used by the command
/// line: never change them.
public enum ModelSource: String, CaseIterable, Sendable, Codable {
    /// A model server the person runs, reached over an OpenAI-compatible API.
    case server
    /// Apple's on-device model (Apple Intelligence).
    case apple

    /// A label for menus and settings.
    public var displayName: String {
        switch self {
        case .server: "Local server"
        case .apple: "Apple Intelligence (on this Mac)"
        }
    }
}

/// Why Apple's on-device model cannot be used.
public enum OnDeviceUnavailableReason: String, CaseIterable, Sendable, Equatable {
    /// macOS is older than 27.
    case systemTooOld
    case deviceNotEligible
    case appleIntelligenceNotEnabled
    case modelNotReady
}

/// Whether Apple's on-device model can be used right now.
public enum OnDeviceAvailability: Sendable, Equatable {
    case available
    case unavailable(OnDeviceUnavailableReason)
}

// MARK: The seam

/// One request to the on-device model.
struct OnDeviceRequest: Sendable, Equatable {
    /// `PromptBuilder`'s system message, unchanged.
    var instructions: String
    /// `PromptBuilder`'s user message, unchanged.
    var prompt: String
    var temperature: Double
    var probabilityThreshold: Double
    var seed: UInt64
    var maximumResponseTokens: Int
}

/// The reply so far, as the framework yields it: the whole text each time, not a delta.
struct OnDeviceSnapshot: Sendable, Equatable {
    var content: String
    /// Tokens generated so far.
    var outputTokens: Int
}

/// Everything the engine needs from the on-device model, so its logic is testable without one.
protocol OnDeviceModel: Sendable {
    var availability: OnDeviceAvailability { get }
    var contextSize: Int { get }
    func supportsLocale(identifier: String) -> Bool
    /// Cumulative snapshots of the reply, as the framework yields them.
    func streamResponse(_ request: OnDeviceRequest) -> AsyncThrowingStream<OnDeviceSnapshot, Error>
}

/// The model on a system without Apple's framework (before macOS 27).
struct TooOldOnDeviceModel: OnDeviceModel {
    var availability: OnDeviceAvailability { .unavailable(.systemTooOld) }
    var contextSize: Int { ParaphraseLimits.defaultContextTokens }
    func supportsLocale(identifier: String) -> Bool { false }
    func streamResponse(_ request: OnDeviceRequest) -> AsyncThrowingStream<OnDeviceSnapshot, Error>
    {
        AsyncThrowingStream {
            $0.finish(throwing: ParaphraseError.onDeviceUnavailable(.systemTooOld))
        }
    }
}
