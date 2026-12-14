import Foundation
import ParaphraseKit

private let allTags = TranslationLanguage.allCases.map(\.rawValue)
private let firstTags = allTags.prefix(allTags.count / 2).joined(separator: ", ")
private let lastTags = allTags.suffix(allTags.count - allTags.count / 2).joined(separator: ", ")

public let usageText = """
    Usage: paraphrase [--mode <mode>] [--language <tag>] [--base-url <url>] [--model <name>]
                      [--diff] [--list-models] [--timing] [text]

    Paraphrases text with a model on an OpenAI-compatible server. Without a text argument the
    text is read from standard input.

    Options:
      --mode <mode>      rephrase (default), formal, casual, shorter, longer, fix-grammar,
                         translate
      --language <tag>   with --mode translate, the language paired with English: text in
                         that language goes into English, any other text into it. Default:
                         the first of the Mac's preferred languages that is on the list,
                         other than English, or zh-Hant-TW when there is none. One of
                         \(firstTags),
                         \(lastTags)
      --base-url <url>   the server (default http://127.0.0.1:8000)
      --model <name>     the model to use (default: the first chat model)
      --diff             after the result, print a word diff: [-removed-] {+inserted+}
                         (not with --mode translate)
      --list-models      list the server's models and exit
      --timing           report time to first token and total time on stderr
      --help             show this help

    """

public struct Arguments: Sendable {
    public var mode = ParaphraseMode.rephrase
    /// The language paired with English in translate mode; nil when `--language` is absent.
    public var language: TranslationLanguage?
    public var baseURL = ServerConfiguration.defaultBaseURL
    public var model: String?
    public var diff = false
    public var listModels = false
    public var timing = false
    public var help = false
    public var text: String?
}

public struct UsageError: Error {
    public let message: String
}

public func parseArguments(_ args: [String]) throws -> Arguments {
    var result = Arguments()
    var index = 0
    var flagsEnded = false

    func value(for flag: String) throws -> String {
        index += 1
        guard index < args.count else { throw UsageError(message: "\(flag) needs a value.") }
        return args[index]
    }

    while index < args.count {
        let arg = args[index]
        if flagsEnded || !arg.hasPrefix("-") || arg == "-" {
            guard result.text == nil else {
                throw UsageError(message: "Only one text is accepted.")
            }
            result.text = arg
        } else {
            switch arg {
            case "--": flagsEnded = true
            case "--help", "-h": result.help = true
            case "--diff": result.diff = true
            case "--list-models": result.listModels = true
            case "--timing": result.timing = true
            case "--model": result.model = try value(for: arg)
            case "--mode":
                let raw = try value(for: arg)
                guard let mode = ParaphraseMode(rawValue: raw) else {
                    throw UsageError(message: "Unknown mode \"\(raw)\".")
                }
                result.mode = mode
            case "--language":
                let raw = try value(for: arg)
                guard let language = TranslationLanguage(rawValue: raw) else {
                    let valid = allTags.joined(separator: ", ")
                    throw UsageError(message: "Unknown language \"\(raw)\". Valid tags: \(valid).")
                }
                result.language = language
            case "--base-url":
                let raw = try value(for: arg)
                guard let url = URL(string: raw), url.scheme != nil, url.host != nil else {
                    throw UsageError(message: "\"\(raw)\" is not a valid URL.")
                }
                result.baseURL = url
            default:
                throw UsageError(message: "Unknown option \(arg).")
            }
        }
        index += 1
    }
    return result
}
