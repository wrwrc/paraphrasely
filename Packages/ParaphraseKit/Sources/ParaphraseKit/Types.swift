import Foundation

/// The kind of rewrite asked for. Each mode has its own prompt.
public enum ParaphraseMode: String, CaseIterable, Sendable, Codable {
    case rephrase
    case formal
    case casual
    case shorter
    case longer
    case fixGrammar = "fix-grammar"
    case translate

    /// A short label for menus and buttons.
    public var displayName: String {
        switch self {
        case .rephrase: "Rephrase"
        case .formal: "Formal"
        case .casual: "Casual"
        case .shorter: "Shorter"
        case .longer: "Longer"
        case .fixGrammar: "Fix grammar"
        case .translate: "Translate"
        }
    }
}

/// Sampling settings sent with each request. A non-zero temperature and a fresh random seed per
/// request let "another version" differ from the last one.
public struct SamplingOptions: Sendable, Equatable {
    public var temperature: Double
    public var topP: Double

    public init(temperature: Double = 0.7, topP: Double = 0.95) {
        self.temperature = temperature
        self.topP = topP
    }
}

/// Where the engine sends its requests: an OpenAI-compatible server it does not own.
public struct ServerConfiguration: Sendable, Equatable {
    public static let defaultBaseURL = URL(string: "http://127.0.0.1:8000")!

    /// The server's base URL, without `/v1`.
    public var baseURL: URL
    /// The model to ask for. When nil the engine picks the first chat model `GET /v1/models`
    /// lists.
    public var modelName: String?
    public var sampling: SamplingOptions

    public init(
        baseURL: URL = ServerConfiguration.defaultBaseURL,
        modelName: String? = nil,
        sampling: SamplingOptions = SamplingOptions()
    ) {
        self.baseURL = baseURL
        self.modelName = modelName
        self.sampling = sampling
    }

    /// Whether the base URL points at this Mac (`localhost`, `127.0.0.0/8` or `::1`). The app can
    /// warn when it does not, since text would then leave the machine.
    public var isLoopback: Bool {
        guard let host = baseURL.host(percentEncoded: false)?.lowercased() else { return false }
        let bare = host.trimmingCharacters(in: CharacterSet(charactersIn: "[]"))
        if bare == "localhost" || bare == "::1" || bare == "0:0:0:0:0:0:0:1" { return true }
        let parts = bare.split(separator: ".", omittingEmptySubsequences: false)
        return parts.count == 4 && parts[0] == "127" && parts.allSatisfy { UInt8($0) != nil }
    }
}

/// A model as `GET /v1/models` lists it.
public struct ServerModel: Sendable, Equatable, Identifiable {
    /// The name to send as `model`.
    public var id: String
    /// The server's own `model_type` field, when it sends one (not part of the OpenAI API).
    public var modelType: String?
    /// The context length the server reports (`max_model_len`, `context_length` or similar),
    /// when it reports one.
    public var contextTokens: Int?

    public init(id: String, modelType: String? = nil, contextTokens: Int? = nil) {
        self.id = id
        self.modelType = modelType
        self.contextTokens = contextTokens
    }
}

/// The limits the engine works within.
public enum ParaphraseLimits {
    /// The context size assumed when the server does not report one.
    public static let defaultContextTokens = 8192
    /// Tokens kept for the system prompt and the message framing.
    public static let promptOverheadTokens = 700

    /// The longest input accepted, in estimated tokens, for a model with the given context: the
    /// context left after the prompt, split so the output can be up to twice the input (Longer).
    public static func maxInputTokens(contextTokens: Int) -> Int {
        max(0, (contextTokens - promptOverheadTokens) / 3)
    }

    /// The output limit for a request, in tokens: room for the answer in the context left after
    /// the prompt and the input, capped at what the mode is likely to need. A translation can
    /// cost several real tokens per estimated one (English into Thai, Hindi or Chinese), so
    /// Translate mode gets a larger share of the room.
    public static func maxOutputTokens(
        estimatedInputTokens estimate: Int, contextTokens: Int, mode: ParaphraseMode
    ) -> Int {
        let wanted =
            mode == .translate ? max(512, estimate * 4 + 256) : max(256, estimate * 3 + 128)
        return max(64, min(contextTokens - promptOverheadTokens - estimate, wanted))
    }
}

/// What a connection check found, for the UI to show.
public enum ConnectionStatus: Sendable, Equatable {
    /// The server answers and offers `model`, which requests will use.
    case ready(model: ServerModel)
    /// Nothing answered at `baseURL`.
    case unreachable(baseURL: URL, reason: String)
    /// The server answers but does not offer the configured model.
    case modelNotOffered(requested: String, offered: [String])
    /// The server answers but lists no chat model.
    case noChatModel(offered: [String])
}

/// Errors the UI can tell apart.
public enum ParaphraseError: Error, Sendable, Equatable, LocalizedError {
    case emptyInput
    case inputTooLong(estimatedTokens: Int, limit: Int)
    case serverUnreachable(baseURL: URL)
    /// The configured model is not among those the server offers.
    case modelNotOffered(requested: String, offered: [String])
    /// The server offers no chat model to pick.
    case noChatModel(offered: [String])
    /// The server answered with an error. `message` is the server's own.
    case requestFailed(status: Int?, message: String)
    /// The model stopped at its output limit (`finish_reason: "length"`), so the text it gave is
    /// cut off. What arrived has been streamed; it must not replace the selection as it is.
    case outputTruncated
    case cancelled
    /// Apple's on-device model cannot be used on this Mac, for `reason`.
    case onDeviceUnavailable(OnDeviceUnavailableReason)
    /// Apple's model stopped the request with its safety guardrails.
    case guardrailViolation
    /// Apple's model refused to rewrite the text.
    case refusal
    /// Apple's model does not support the language of the text. `languageCode` is a BCP 47
    /// language code such as "th".
    case unsupportedLanguage(languageCode: String)

    public var errorDescription: String? {
        switch self {
        case .emptyInput:
            "There is no text to paraphrase."
        case .inputTooLong(let estimated, let limit):
            "The text is too long: about \(estimated) tokens, and the limit is \(limit). "
                + "Select a shorter passage."
        case .serverUnreachable(let url):
            "Cannot reach the model server at \(url.absoluteString). Check that it is running."
        case .modelNotOffered(let requested, let offered):
            "The server does not offer the model \"\(requested)\". "
                + "Offered: \(offered.isEmpty ? "none" : offered.joined(separator: ", "))."
        case .noChatModel(let offered):
            "The server offers no chat model"
                + (offered.isEmpty ? "." : " (it lists: \(offered.joined(separator: ", "))).")
        case .requestFailed(let status, let message):
            if let status {
                "The server refused the request (HTTP \(status)): \(message)"
            } else {
                "The request failed: \(message)"
            }
        case .outputTruncated:
            "The model stopped before finishing, so the result is cut off. "
                + "Try again with a shorter passage."
        case .cancelled:
            "The request was cancelled."
        case .onDeviceUnavailable(let reason):
            switch reason {
            case .systemTooOld: "Apple Intelligence needs macOS 27 or later."
            case .deviceNotEligible: "This Mac can't run Apple Intelligence."
            case .appleIntelligenceNotEnabled:
                "Apple Intelligence is turned off. "
                    + "Turn it on in System Settings > Apple Intelligence & Siri."
            case .modelNotReady:
                "Apple's model isn't ready yet; it may still be downloading. Try again later."
            }
        case .guardrailViolation:
            "Apple's model declined this text: its safety guardrails stopped the request."
        case .refusal:
            "Apple's model refused to rewrite this text."
        case .unsupportedLanguage(let code):
            "Apple's model does not support "
                + (Locale(identifier: "en").localizedString(forLanguageCode: code) ?? code) + "."
        }
    }
}

/// One message of an OpenAI-style chat request.
public struct ChatMessage: Sendable, Equatable, Codable {
    public enum Role: String, Sendable, Codable { case system, user, assistant }
    public var role: Role
    public var content: String

    public init(role: Role, content: String) {
        self.role = role
        self.content = content
    }
}
