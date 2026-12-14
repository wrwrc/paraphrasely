import Foundation
import ParaphraseKit

private let allTags = TranslationLanguage.allCases.map(\.rawValue)
private let firstTags = allTags.prefix(allTags.count / 2).joined(separator: ", ")
private let lastTags = allTags.suffix(allTags.count - allTags.count / 2).joined(separator: ", ")

public let usageText = """
    Usage: paraphrase [--mode <mode> | --instruction <text> [--rule <keep|pair|free>]]
                      [--language <tag>] [--base-url <url>] [--model <name>]
                      [--source <server|apple>] [--diff] [--list-models] [--timing] [text]

    Paraphrases text with a model on an OpenAI-compatible server, or with Apple's on-device
    model. Without a text argument the text is read from standard input.

    Options:
      --mode <mode>      rephrase (default), formal, casual, shorter, longer, fix-grammar,
                         translate
      --instruction <text>
                         a custom instruction instead of --mode, up to
                         \(ParaphraseMode.maxInstructionLength) characters. With --rule pair,
                         {language} in it stands for the language the text goes into
      --rule <rule>      with --instruction, the language of the result: keep (default), the
                         language of the text; pair, translate between English and --language
                         as --mode translate does; free, whatever the instruction says
      --language <tag>   with --mode translate or --rule pair, the language paired with
                         English: text in that language goes into English, any other text
                         into it. Default: the first of the Mac's preferred languages that is
                         on the list, other than English, or zh-Hant-TW when there is none.
                         One of \(firstTags),
                         \(lastTags)
      --source <source>  where rewrites come from: server (default), the model server; apple,
                         Apple's on-device model (macOS 27 and Apple Intelligence)
      --base-url <url>   the server (default http://127.0.0.1:8000); --source server only
      --model <name>     the model to use (default: the first chat model); --source server only
      --max-output-tokens <n>
                         cap the output limit at n tokens, to force a cut-off; --source apple
                         only
      --diff             after the result, print a word diff: [-removed-] {+inserted+}
                         (not with --mode translate or --rule pair)
      --list-models      list the server's models and exit; --source server only
      --timing           report time to first token and total time on stderr
      --help             show this help

    """

public struct Arguments: Sendable {
    public var mode = ParaphraseMode.rephrase
    /// The language paired with English in a pair mode; nil when `--language` is absent.
    public var language: TranslationLanguage?
    public var source = ModelSource.server
    public var baseURL = ServerConfiguration.defaultBaseURL
    public var model: String?
    /// Caps the on-device engine's output limit; nil when `--max-output-tokens` is absent.
    public var maxOutputTokens: Int?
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
    var serverOnly: [String] = []
    var modeGiven = false
    var instruction: String?
    var rule: ParaphraseMode.OutputLanguage?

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
            case "--list-models":
                result.listModels = true
                serverOnly.append(arg)
            case "--timing": result.timing = true
            case "--model":
                result.model = try value(for: arg)
                serverOnly.append(arg)
            case "--source":
                let raw = try value(for: arg)
                guard let source = ModelSource(rawValue: raw) else {
                    let valid = ModelSource.allCases.map(\.rawValue).joined(separator: ", ")
                    throw UsageError(message: "Unknown source \"\(raw)\". Valid sources: \(valid).")
                }
                result.source = source
            case "--max-output-tokens":
                let raw = try value(for: arg)
                guard let count = Int(raw), count > 0 else {
                    throw UsageError(
                        message: "\"\(raw)\" is not a positive number of tokens.")
                }
                result.maxOutputTokens = count
            case "--mode":
                let raw = try value(for: arg)
                guard let mode = ParaphraseMode(rawValue: raw) else {
                    throw UsageError(message: "Unknown mode \"\(raw)\".")
                }
                result.mode = mode
                modeGiven = true
            case "--instruction":
                instruction = try value(for: arg)
            case "--rule":
                let raw = try value(for: arg)
                guard let parsed = ParaphraseMode.OutputLanguage(rawValue: raw) else {
                    let valid = ParaphraseMode.OutputLanguage.allCases.map(\.rawValue)
                        .joined(separator: ", ")
                    throw UsageError(message: "Unknown rule \"\(raw)\". Valid rules: \(valid).")
                }
                rule = parsed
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
                serverOnly.append(arg)
            default:
                throw UsageError(message: "Unknown option \(arg).")
            }
        }
        index += 1
    }
    if result.source == .apple, let flag = serverOnly.first {
        throw UsageError(message: "\(flag) applies to --source server only.")
    }
    if result.source == .server, result.maxOutputTokens != nil {
        throw UsageError(message: "--max-output-tokens applies to --source apple only.")
    }
    if let instruction {
        guard !modeGiven else {
            throw UsageError(message: "--instruction cannot be combined with --mode.")
        }
        let custom = ParaphraseMode(
            id: "custom", name: "Custom", instruction: instruction,
            outputLanguage: rule ?? .keep)
        switch custom.problem {
        case .blankInstruction:
            throw UsageError(message: "--instruction needs a text that is not blank.")
        case .instructionTooLong:
            throw UsageError(
                message: "--instruction is longer than "
                    + "\(ParaphraseMode.maxInstructionLength) characters.")
        default:
            break
        }
        result.mode = custom
    } else if rule != nil {
        throw UsageError(message: "--rule applies to --instruction only.")
    }
    return result
}
