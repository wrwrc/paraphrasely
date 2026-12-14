import Darwin
import Foundation
import SelectionKit

let usage = """
    usage: selection-probe <command>

    commands:
      status                                  show the Accessibility permission
      capture [--delay <seconds>]             capture the selection of the front app
      replace [--delay <seconds>] <text>      capture, then replace the selection with <text>
      help                                    show this message

    The default delay is 3 seconds, to give you time to select text in another app.
    """

func fail(_ message: String, code: Int32) -> Never {
    FileHandle.standardError.write(Data((message + "\n").utf8))
    exit(code)
}

func usageError() -> Never {
    fail(usage, code: 2)
}

@MainActor
func status() {
    if AccessibilityPermission.isTrusted() {
        print("accessibility: trusted")
    } else {
        print("accessibility: not trusted")
        print(
            "Add this binary, or the terminal running it, in System Settings > "
                + "Privacy & Security > Accessibility.")
    }
}

/// Parses `[--delay <seconds>]` and returns the delay and the remaining arguments.
func parseDelay(_ args: [String]) -> (delay: Double, rest: [String]) {
    guard args.first == "--delay" else { return (3, args) }
    guard args.count >= 2, let delay = Double(args[1]), delay.isFinite, delay >= 0 else {
        usageError()
    }
    return (delay, Array(args.dropFirst(2)))
}

@MainActor
func waitThenCapture(delay: Double) async -> Capture {
    let shown = delay.rounded() == delay ? String(Int(delay)) : String(delay)
    print("Select text in another app; capturing in \(shown) s...")
    try? await Task.sleep(for: .seconds(delay))
    do {
        return try await SelectionService.live().capture()
    } catch {
        fail("capture failed: \(error)", code: 1)
    }
}

func describe(_ capture: Capture) {
    let source = capture.source
    print("method: \(capture.method)")
    print("source app name: \(source.name ?? "nil")")
    print("source app bundle id: \(source.bundleIdentifier ?? "nil")")
    print("source app pid: \(source.pid)")
    print("text: \"\(capture.text)\"")
    if let range = capture.selectedRange {
        print("selected range: location \(range.location), length \(range.length)")
    } else {
        print("selected range: nil")
    }
    print("bounds: \(capture.bounds.map { "\($0)" } ?? "nil")")
    print("element: \(capture.element == nil ? "absent" : "present")")
}

func summary(_ capture: Capture) -> String {
    let app = capture.source.name ?? capture.source.bundleIdentifier ?? "pid \(capture.source.pid)"
    return "captured \(capture.text.count) characters from \(app) via \(capture.method)"
}

@MainActor
func runCapture(_ args: [String]) async {
    let (delay, rest) = parseDelay(args)
    guard rest.isEmpty else { usageError() }
    describe(await waitThenCapture(delay: delay))
}

@MainActor
func runReplace(_ args: [String]) async {
    let (delay, rest) = parseDelay(args)
    guard rest.count == 1 else { usageError() }
    let capture = await waitThenCapture(delay: delay)
    print(summary(capture))
    do {
        let method = try await SelectionService.live().replace(capture, with: rest[0])
        print("replaced via \(method)")
    } catch {
        fail("replace failed: \(error)", code: 1)
    }
}

@main
struct SelectionProbe {
    @MainActor
    static func main() async {
        let args = Array(CommandLine.arguments.dropFirst())
        guard let command = args.first else { usageError() }
        let rest = Array(args.dropFirst())
        switch command {
        case "status":
            guard rest.isEmpty else { usageError() }
            status()
        case "capture":
            await runCapture(rest)
        case "replace":
            await runReplace(rest)
        case "--help", "help":
            print(usage)
        default:
            usageError()
        }
        exit(0)
    }
}
