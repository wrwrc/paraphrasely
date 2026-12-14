import Dispatch
import Foundation
import ParaphraseCLI
import ParaphraseKit

func writeStderr(_ text: String) {
    FileHandle.standardError.write(Data(text.utf8))
}

func writeStdout(_ text: String) {
    FileHandle.standardOutput.write(Data(text.utf8))
}

func readStandardInput() -> String {
    String(decoding: FileHandle.standardInput.readDataToEndOfFile(), as: UTF8.self)
}

func milliseconds(_ duration: Duration) -> Int {
    let parts = duration.components
    return Int(parts.seconds * 1000 + parts.attoseconds / 1_000_000_000_000_000)
}

func wdiff(_ segments: [DiffSegment]) -> String {
    segments.map { segment in
        switch segment.kind {
        case .unchanged: segment.text
        case .removed: "[-\(segment.text)-]"
        case .inserted: "{+\(segment.text)+}"
        }
    }.joined()
}

func listModels(_ engine: ParaphraseEngine) async throws(ParaphraseError) {
    let models = try await engine.availableModels()
    let chat = Set(try await engine.chatModels().map(\.id))
    for model in models {
        let type = model.modelType ?? "unknown type"
        let context = model.contextTokens.map { "context \($0)" } ?? "context unknown"
        let kind = chat.contains(model.id) ? "chat" : "not chat"
        writeStdout("\(model.id)\t\(type)\t\(context)\t\(kind)\n")
    }
}

/// Streams the rewrite to standard output, then the diff and timing the options ask for.
func stream(
    _ deltas: AsyncThrowingStream<String, Error>, text: String, arguments: Arguments
) async throws {
    let clock = ContinuousClock()
    let start = clock.now
    var firstToken: Duration?
    var result = ""
    for try await delta in deltas {
        if firstToken == nil { firstToken = clock.now - start }
        result += delta
        writeStdout(delta)
    }
    let total = clock.now - start
    if Task.isCancelled { throw ParaphraseError.cancelled }
    if isatty(STDOUT_FILENO) != 0 && !result.hasSuffix("\n") { writeStdout("\n") }
    if arguments.diff && arguments.mode.outputLanguage == .pair {
        writeStderr("note: --diff is skipped for a translating mode.\n")
    } else if arguments.diff {
        let separated = result.hasSuffix("\n") || isatty(STDOUT_FILENO) != 0
        writeStdout((separated ? "" : "\n") + "--- diff ---\n")
        writeStdout(wdiff(WordDiff.diff(original: text, revised: result)) + "\n")
    }
    if arguments.timing {
        let first = milliseconds(firstToken ?? total)
        writeStderr("time to first token: \(first) ms, total: \(milliseconds(total)) ms\n")
    }
}

/// Rewrites with a model on the server.
func executeServer(_ arguments: Arguments) async throws -> Int32 {
    let configuration = ServerConfiguration(baseURL: arguments.baseURL, modelName: arguments.model)
    let engine = ParaphraseEngine(configuration: configuration)
    if arguments.listModels {
        try await listModels(engine)
        return 0
    }
    let text = arguments.text ?? readStandardInput()
    if text.allSatisfy(\.isWhitespace) { throw ParaphraseError.emptyInput }

    let model = try await engine.resolvedModel()
    let context = model.contextTokens ?? ParaphraseLimits.defaultContextTokens
    let url = arguments.baseURL.absoluteString
    writeStderr("model: \(model.id) (context \(context)) at \(url)\n")
    if !configuration.isLoopback {
        writeStderr("warning: this server is not on this Mac; the text will leave it.\n")
    }
    let language =
        arguments.language ?? TranslationLanguage.preferred(from: Locale.preferredLanguages)
    try await stream(
        engine.paraphrase(text, mode: arguments.mode, translationLanguage: language),
        text: text, arguments: arguments)
    return 0
}

/// Rewrites with Apple's on-device model.
func executeApple(_ arguments: Arguments) async throws -> Int32 {
    let engine = OnDeviceEngine(maxOutputTokens: arguments.maxOutputTokens)
    if case .unavailable(let reason) = engine.availability() {
        throw ParaphraseError.onDeviceUnavailable(reason)
    }
    let text = arguments.text ?? readStandardInput()
    if text.allSatisfy(\.isWhitespace) { throw ParaphraseError.emptyInput }

    writeStderr("model: Apple on-device (context \(engine.contextTokens))\n")
    let language =
        arguments.language ?? TranslationLanguage.preferred(from: Locale.preferredLanguages)
    if arguments.mode.outputLanguage == .pair && !engine.supports(language) {
        let name = Locale(identifier: "en").localizedString(forLanguageCode: language.rawValue)
        writeStderr(
            "note: Apple's model does not list \(name ?? language.rawValue); trying anyway.\n")
    }
    try await stream(
        engine.paraphrase(text, mode: arguments.mode, translationLanguage: language),
        text: text, arguments: arguments)
    return 0
}

/// Runs the whole command and returns the exit code.
func execute(_ arguments: Arguments) async -> Int32 {
    do {
        switch arguments.source {
        case .server: return try await executeServer(arguments)
        case .apple: return try await executeApple(arguments)
        }
    } catch let error as ParaphraseError {
        if error == .cancelled {
            writeStderr("cancelled\n")
            return 130
        }
        writeStderr("error: \(error.errorDescription ?? "\(error)")\n")
        return 1
    } catch {
        writeStderr("error: \(error.localizedDescription)\n")
        return 1
    }
}

let arguments: Arguments
do {
    arguments = try parseArguments(Array(CommandLine.arguments.dropFirst()))
} catch let error as UsageError {
    writeStderr("error: \(error.message)\n\(usageText)")
    exit(2)
} catch {
    exit(2)
}
if arguments.help {
    writeStdout(usageText)
    exit(0)
}

/// Not main-actor isolated, so the handlers may run on the global queue.
nonisolated func installInterruptHandler(cancelling work: Task<Int32, Never>)
    -> any DispatchSourceSignal
{
    signal(SIGINT, SIG_IGN)
    let source = DispatchSource.makeSignalSource(signal: SIGINT, queue: .global())
    source.setEventHandler { @Sendable in
        work.cancel()
        // Backstop in case a cancelled request does not unwind at once.
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.5) { @Sendable in
            writeStderr("cancelled\n")
            exit(130)
        }
    }
    source.resume()
    return source
}

let work = Task { await execute(arguments) }
let interrupt = installInterruptHandler(cancelling: work)
let code = await work.value
withExtendedLifetime(interrupt) {}
exit(code)
