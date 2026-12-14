import Foundation
import ParaphraseKit

let usageText = """
    Usage: paraphrase [--mode <mode>] [--base-url <url>] [--model <name>] [--diff]
                      [--list-models] [--timing] [text]

    Paraphrases text with a model on an OpenAI-compatible server. Without a text argument the
    text is read from standard input.

    Options:
      --mode <mode>      rephrase (default), formal, casual, shorter, longer, fix-grammar
      --base-url <url>   the server (default http://127.0.0.1:8000)
      --model <name>     the model to use (default: the first chat model)
      --diff             after the result, print a word diff: [-removed-] {+inserted+}
      --list-models      list the server's models and exit
      --timing           report time to first token and total time on stderr
      --help             show this help

    """

struct Arguments {
    var mode = ParaphraseMode.rephrase
    var baseURL = ServerConfiguration.defaultBaseURL
    var model: String?
    var diff = false
    var listModels = false
    var timing = false
    var help = false
    var text: String?
}

struct UsageError: Error {
    let message: String
}

func parseArguments(_ args: [String]) throws -> Arguments {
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
