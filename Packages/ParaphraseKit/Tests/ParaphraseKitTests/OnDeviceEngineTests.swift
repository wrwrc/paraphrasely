import Foundation
import FoundationModels
import Testing

@testable import ParaphraseKit

// MARK: Fake model

/// A stand-in for Apple's model: replays scripted snapshots, then finishes or fails, and records
/// what it was asked.
final class FakeOnDeviceModel: OnDeviceModel, @unchecked Sendable {
    // @unchecked: all mutable state is guarded by `lock`.
    private let lock = NSLock()
    private var _requests: [OnDeviceRequest] = []
    private var _localeQueries: [String] = []
    private var _terminated = false

    var availability = OnDeviceAvailability.available
    var contextSize = 4096
    var snapshots: [OnDeviceSnapshot] = []
    var failure: Error?
    /// Keeps the stream open after the snapshots, until the consumer ends it.
    var hold = false
    var supportedLocales: Set<String> = []

    var requests: [OnDeviceRequest] { lock.withLock { _requests } }
    var localeQueries: [String] { lock.withLock { _localeQueries } }
    var terminated: Bool { lock.withLock { _terminated } }

    /// Scripts cumulative snapshots of `texts`, each reporting `tokens` generated tokens.
    func reply(_ texts: String..., tokens: Int = 5) {
        snapshots = texts.map { OnDeviceSnapshot(content: $0, outputTokens: tokens) }
    }

    func supportsLocale(identifier: String) -> Bool {
        lock.withLock { _localeQueries.append(identifier) }
        return supportedLocales.contains(identifier)
    }

    func streamResponse(_ request: OnDeviceRequest) -> AsyncThrowingStream<OnDeviceSnapshot, Error>
    {
        lock.withLock { _requests.append(request) }
        return AsyncThrowingStream { continuation in
            for snapshot in snapshots { continuation.yield(snapshot) }
            if hold {
                continuation.onTermination = { _ in self.lock.withLock { self._terminated = true } }
            } else if let failure {
                continuation.finish(throwing: failure)
            } else {
                continuation.finish()
            }
        }
    }
}

/// What a stream gave: the deltas it yielded and the error it failed with, if any.
struct Collected: Equatable {
    var text: String
    var failure: ParaphraseError?
}

func collectDeltas(_ stream: AsyncThrowingStream<String, Error>) async -> Collected {
    var text = ""
    do {
        for try await delta in stream { text += delta }
        return Collected(text: text, failure: nil)
    } catch {
        return Collected(text: text, failure: error as? ParaphraseError)
    }
}

private func engine(_ model: FakeOnDeviceModel) -> OnDeviceEngine {
    OnDeviceEngine(model: model, sampling: SamplingOptions())
}

private func run(
    _ model: FakeOnDeviceModel, _ text: String = "Hello there",
    mode: ParaphraseMode = .rephrase, language: TranslationLanguage = .japanese
) async -> Collected {
    await collectDeltas(
        engine(model).paraphrase(text, mode: mode, translationLanguage: language))
}

// MARK: Streaming

@Test func onDeviceStreamsCleanedTextWithWhitespaceCarried() async {
    let model = FakeOnDeviceModel()
    model.reply("  \"Hi", "  \"Hi there", "  \"Hi there\"  ")
    let result = await run(model, "\n Hello there \n")
    #expect(result == Collected(text: "\n Hi there \n", failure: nil))
}

@Test func onDeviceRequestCarriesThePromptsAndSampling() async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hi")
    _ = await run(model, "  Hello there \n", mode: .formal)
    let request = try #require(model.requests.first)
    let messages = PromptBuilder.messages(
        for: "Hello there", mode: .formal, translationLanguage: .japanese)
    #expect(request.instructions == messages[0].content)
    #expect(request.prompt == messages[1].content)
    #expect(request.temperature == 0.7)
    #expect(request.probabilityThreshold == 0.95)
    let estimate = InputPreparation.estimateTokens("Hello there")
    #expect(
        request.maximumResponseTokens
            == ParaphraseLimits.maxOutputTokens(
                estimatedInputTokens: estimate, contextTokens: 4096, mode: .formal))
}

@Test func onDeviceRequestUsesTheEnginesSampling() async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hi")
    let engine = OnDeviceEngine(
        model: model, sampling: SamplingOptions(temperature: 0.2, topP: 0.5))
    _ = await collectDeltas(engine.paraphrase("Hello", translationLanguage: .japanese))
    let request = try #require(model.requests.first)
    #expect(request.temperature == 0.2)
    #expect(request.probabilityThreshold == 0.5)
}

@Test func onDeviceTranslateGetsTheLargerOutputBudget() async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hi")
    _ = await run(model, mode: .rephrase)
    _ = await run(model, mode: .translate)
    let limits = model.requests.map(\.maximumResponseTokens)
    #expect(limits.count == 2)
    #expect(limits[1] > limits[0])
    #expect(limits[0] == 256)
    #expect(limits[1] == 512)
}

@Test func outputLimitFormulaIsTheServersArithmetic() {
    #expect(
        ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: 100, contextTokens: 8192, mode: .rephrase) == 428)
    #expect(
        ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: 100, contextTokens: 8192, mode: .translate) == 656)
    #expect(
        ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: 100, contextTokens: 900, mode: .rephrase) == 100)
    #expect(
        ParaphraseLimits.maxOutputTokens(
            estimatedInputTokens: 100, contextTokens: 100, mode: .rephrase) == 64)
}

@Test func theOutputCapLowersTheLimitOnly() async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hi")
    let capped = OnDeviceEngine(model: model, sampling: SamplingOptions(), maxOutputTokens: 16)
    _ = await collectDeltas(capped.paraphrase("Hello", translationLanguage: .japanese))
    let high = OnDeviceEngine(model: model, sampling: SamplingOptions(), maxOutputTokens: 100_000)
    _ = await collectDeltas(high.paraphrase("Hello", translationLanguage: .japanese))
    #expect(model.requests.map(\.maximumResponseTokens) == [16, 256])
}

@Test func twoRequestsGetDifferentSeeds() async {
    let model = FakeOnDeviceModel()
    model.reply("Hi")
    for _ in 0..<4 { _ = await run(model) }
    #expect(Set(model.requests.map(\.seed)).count > 1)
}

// MARK: Refusing before the model

@Test(arguments: ["", "   ", "\n\t "])
func emptyInputNeverReachesTheModel(text: String) async {
    let model = FakeOnDeviceModel()
    let result = await run(model, text)
    #expect(result.failure == .emptyInput)
    #expect(model.requests.isEmpty)
}

@Test func emptyInputIsReportedBeforeUnavailability() async {
    let model = FakeOnDeviceModel()
    model.availability = .unavailable(.modelNotReady)
    #expect(await run(model, " ").failure == .emptyInput)
}

@Test func inputTooLongForTheModelsContextFailsWithoutARequest() async {
    let model = FakeOnDeviceModel()
    model.contextSize = 1000
    let result = await run(model, String(repeating: "a", count: 3000))
    #expect(
        result.failure
            == .inputTooLong(
                estimatedTokens: InputPreparation.estimateTokens(
                    String(repeating: "a", count: 3000)),
                limit: ParaphraseLimits.maxInputTokens(contextTokens: 1000)))
    #expect(model.requests.isEmpty)
}

@Test(arguments: OnDeviceUnavailableReason.allCases)
func anUnavailableModelFailsWithItsReasonAndNoRequest(reason: OnDeviceUnavailableReason) async {
    let model = FakeOnDeviceModel()
    model.availability = .unavailable(reason)
    let result = await run(model)
    #expect(result == Collected(text: "", failure: .onDeviceUnavailable(reason)))
    #expect(model.requests.isEmpty)
}

@Test func theEngineReportsTheModelsAvailabilityAndContext() {
    let model = FakeOnDeviceModel()
    model.contextSize = 4321
    #expect(engine(model).availability() == .available)
    #expect(engine(model).contextTokens == 4321)
    model.availability = .unavailable(.deviceNotEligible)
    #expect(engine(model).availability() == .unavailable(.deviceNotEligible))
}

@Test func thisMacIsSupported() {
    #expect(OnDeviceEngine.isSystemSupported)
}

@Test func languageSupportAsksTheModelWithTheRawValue() {
    let model = FakeOnDeviceModel()
    model.supportedLocales = ["ja", "zh-Hant-TW"]
    let engine = engine(model)
    #expect(engine.supports(.japanese))
    #expect(engine.supports(.traditionalChinese))
    #expect(!engine.supports(.korean))
    #expect(model.localeQueries == ["ja", "zh-Hant-TW", "ko"])
}

// MARK: Errors

@available(macOS 27, *)
private let languageThai = LanguageModelError.UnsupportedLanguageOrLocale(
    languageCode: Locale.LanguageCode("th"), debugDescription: "")

@available(macOS 27, *)
private func frameworkErrors() -> [(LanguageModelError, ParaphraseError)] {
    [
        (.guardrailViolation(.init(debugDescription: "")), .guardrailViolation),
        (.refusal(.init(explanation: "no", debugDescription: "")), .refusal),
        (.unsupportedLanguageOrLocale(languageThai), .unsupportedLanguage(languageCode: "th")),
        (
            .contextSizeExceeded(.init(contextSize: 4096, tokenCount: 5000, debugDescription: "")),
            .inputTooLong(
                estimatedTokens: InputPreparation.estimateTokens("Hello there"),
                limit: ParaphraseLimits.maxInputTokens(contextTokens: 4096))
        ),
        (
            .rateLimited(.init(resetDate: nil, debugDescription: "")),
            .requestFailed(status: nil, message: "Apple's model is busy. Try again in a moment.")
        ),
        (
            .timeout(.init(debugDescription: "")),
            .requestFailed(status: nil, message: "Apple's model took too long to answer.")
        ),
    ]
}

@available(macOS 27, *)
@Test func everyFrameworkErrorMapsToItsFailure() async {
    for (error, expected) in frameworkErrors() {
        let model = FakeOnDeviceModel()
        model.failure = error
        let result = await run(model)
        #expect(result.failure == expected, "\(error)")
    }
}

@available(macOS 27, *)
@Test func deltasThatArrivedBeforeAFrameworkErrorAreKept() async {
    let model = FakeOnDeviceModel()
    model.reply("Hello")
    model.failure = LanguageModelError.timeout(.init(debugDescription: ""))
    let result = await run(model)
    #expect(result.text == "Hello")
    #expect(result.failure != nil)
}

@Test func aCancellationErrorMapsToCancelled() async {
    let model = FakeOnDeviceModel()
    model.failure = CancellationError()
    #expect(await run(model).failure == .cancelled)
}

@Test func anUnknownErrorMapsToRequestFailed() async {
    struct Odd: LocalizedError { var errorDescription: String? { "odd trouble" } }
    let model = FakeOnDeviceModel()
    model.failure = Odd()
    #expect(await run(model).failure == .requestFailed(status: nil, message: "odd trouble"))
}

@Test func aParaphraseErrorPassesThrough() async {
    let model = FakeOnDeviceModel()
    model.failure = ParaphraseError.refusal
    #expect(await run(model).failure == .refusal)
}

@Test func unsupportedLanguageNamesTheLanguage() {
    #expect(
        ParaphraseError.unsupportedLanguage(languageCode: "th").errorDescription
            == "Apple's model does not support Thai.")
    #expect(
        ParaphraseError.unsupportedLanguage(languageCode: "zzzz").errorDescription
            == "Apple's model does not support zzzz.")
}

@Test(arguments: OnDeviceUnavailableReason.allCases)
func everyUnavailableReasonHasAnError(reason: OnDeviceUnavailableReason) {
    let message = ParaphraseError.onDeviceUnavailable(reason).errorDescription
    #expect(message?.isEmpty == false)
}

@Test func modelSourceRawValuesAreAStoredFormat() {
    #expect(ModelSource.server.rawValue == "server")
    #expect(ModelSource.apple.rawValue == "apple")
    #expect(ModelSource.allCases.count == 2)
    #expect(ModelSource.server.displayName == "Local server")
    #expect(ModelSource.apple.displayName == "Apple Intelligence (on this Mac)")
}

// MARK: Cut-off

@Test(arguments: [16, 17, 40])
func aReplyAtOrPastTheLimitIsDeliveredThenTruncated(tokens: Int) async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hel", "Hello wor", tokens: tokens)
    let engine = OnDeviceEngine(model: model, sampling: SamplingOptions(), maxOutputTokens: 16)
    let result = await collectDeltas(engine.paraphrase("Hi", translationLanguage: .japanese))
    #expect(result == Collected(text: "Hello wor", failure: .outputTruncated))
}

@Test func aReplyBelowTheLimitFinishesNormally() async {
    let model = FakeOnDeviceModel()
    model.reply("Hel", "Hello wor", tokens: 15)
    let engine = OnDeviceEngine(model: model, sampling: SamplingOptions(), maxOutputTokens: 16)
    let result = await collectDeltas(engine.paraphrase("Hi", translationLanguage: .japanese))
    #expect(result == Collected(text: "Hello wor", failure: nil))
}

// MARK: Revised snapshots

@Test func aRevisionThatTheCleanedTextCompletesYieldsTheCleanedWhole() async {
    let model = FakeOnDeviceModel()
    model.reply("Hel", "Hex", "Hello there friend")
    let result = await run(model, "Hi")
    #expect(result == Collected(text: "Hello there friend", failure: nil))
}

@Test func aRevisionThatContradictsWhatWasSentFails() async {
    let model = FakeOnDeviceModel()
    model.reply("Hello", "Goodbye", "Goodbye now")
    let result = await run(model, "Hi")
    #expect(result.text == "Hello")
    #expect(
        result.failure
            == .requestFailed(
                status: nil, message: "Apple's model revised text it had already sent. Try again."))
}

@Test func aRepeatedSnapshotIsNotARevision() async {
    let model = FakeOnDeviceModel()
    model.reply("Hello", "Hello", "Hello there")
    #expect(await run(model, "Hi") == Collected(text: "Hello there", failure: nil))
}

// MARK: Nothing and cancelling

@Test(arguments: [[], [""], ["", "   "]])
func noTextIsAnError(texts: [String]) async {
    let model = FakeOnDeviceModel()
    model.snapshots = texts.map { OnDeviceSnapshot(content: $0, outputTokens: 0) }
    let result = await run(model)
    #expect(
        result.failure == .requestFailed(status: nil, message: "The model returned no text."))
}

@Test func cancellingTheConsumerCancelsTheModelRequest() async throws {
    let model = FakeOnDeviceModel()
    model.reply("Hello")
    model.hold = true
    let stream = engine(model).paraphrase("Hi", translationLanguage: .japanese)
    let consumer = Task {
        var count = 0
        for try await _ in stream { count += 1 }
        return count
    }
    try await waitUntil { !model.requests.isEmpty }
    consumer.cancel()
    _ = try? await consumer.value
    try await waitUntil { model.terminated }
}

private func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(10)
    while !condition() {
        if ContinuousClock.now > deadline {
            Issue.record("condition not met within 10 seconds")
            return
        }
        try await Task.sleep(for: .milliseconds(10))
    }
}

@Test func onDeviceLongInstructionLowersTheInputLimit() async {
    let model = FakeOnDeviceModel()
    model.contextSize = 2000
    let instruction = String(repeating: "a", count: ParaphraseMode.maxInstructionLength)
    let mode = ParaphraseMode(
        id: "c", name: "C", instruction: instruction, outputLanguage: .free)
    // Fits with a built-in's overhead, not with this one's.
    let text = String(repeating: "b", count: 1200)
    let limit = ParaphraseLimits.maxInputTokens(contextTokens: 2000, mode: mode)
    let estimate = InputPreparation.estimateTokens(text)
    #expect(estimate <= ParaphraseLimits.maxInputTokens(contextTokens: 2000))
    #expect(estimate > limit)
    let result = await run(model, text, mode: mode)
    #expect(result.failure == .inputTooLong(estimatedTokens: estimate, limit: limit))
    #expect(model.requests.isEmpty)
}
