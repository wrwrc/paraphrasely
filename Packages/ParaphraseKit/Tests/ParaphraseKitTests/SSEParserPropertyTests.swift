import Foundation
import PropertyKit
import Testing

@testable import ParaphraseKit

private func draw(_ range: ClosedRange<Int>, _ g: inout SeededGenerator) -> Int {
    Gen<Int>.int(in: range).generate(using: &g)
}

/// A line's text: no CR or LF; ASCII, punctuation, CJK, emoji (multi-byte UTF-8), combining marks.
private let lineText: Gen<String> = .string(
    of: .frequency([
        (20, .asciiLetter), (5, .element(of: [" ", " ", "\t"])), (4, .punctuation), (3, .digit),
        (4, .cjk), (2, .combining), (2, .emoji),
    ]),
    length: 0...12)

/// A generated stream with the payloads it must produce.
private struct Stream: CustomDebugStringConvertible {
    var bytes: [UInt8]
    var payloads: [String]
    var debugDescription: String {
        "Stream(text: \(String(reflecting: String(decoding: bytes, as: UTF8.self))), "
            + "payloads: \(payloads))"
    }
}

/// Builds a stream of events: each has comments, other fields and zero or more data lines, in a
/// random order, with random CR, LF or CRLF line endings and a blank line to close it. The last
/// event is sometimes left open (no blank line) and its last line sometimes unterminated.
private let streams: Gen<Stream> = Gen { g in
    var text = ""
    var payloads: [String] = []
    var previousEndedInCR = false
    func endLine(blank: Bool = false) {
        var choices = ["\n", "\r\n", "\r"]
        // A blank line written as LF straight after a CR-terminated line would read as that
        // line's CRLF, so the blank line would be lost.
        if blank && previousEndedInCR { choices = ["\r\n", "\r"] }
        let ending = choices[draw(0...(choices.count - 1), &g)]
        text += ending
        previousEndedInCR = ending == "\r"
    }
    let eventCount = draw(0...5, &g)
    for index in 0..<eventCount {
        var lines: [String] = []
        var dataLines: [String] = []
        for _ in 0..<draw(1...5, &g) {
            let value = lineText.generate(using: &g)
            switch draw(0...5, &g) {
            case 0: lines.append(": " + value)
            case 1:
                lines.append(["event: ", "id: ", "retry: ", "x-other:"][draw(0...3, &g)] + value)
            case 2: lines.append("noColon")
            case 3 where !value.hasPrefix(" "):
                lines.append("data:" + value)  // no space after the colon
                dataLines.append(value)
            default:
                lines.append("data: " + value)
                dataLines.append(value)
            }
        }
        let last = index == eventCount - 1
        let open = last && draw(0...3, &g) == 0
        for (lineIndex, line) in lines.enumerated() {
            text += line
            let finalLine = open && lineIndex == lines.count - 1
            if !(finalLine && draw(0...1, &g) == 0) { endLine() }
        }
        if !open { endLine(blank: true) }
        if !dataLines.isEmpty { payloads.append(dataLines.joined(separator: "\n")) }
    }
    return Stream(bytes: Array(text.utf8), payloads: payloads)
}

private func parse(_ chunks: [[UInt8]]) -> [String] {
    var parser = SSEParser()
    var events: [String] = []
    for chunk in chunks { events += parser.feed(chunk) }
    return events + parser.finish()
}

/// For any stream of events (multi-byte data, multi-line data, comments, other fields, CR, LF and
/// CRLF line endings, a last event left open, a last line left unterminated) cut into chunks at
/// any byte offsets, including inside a multi-byte character and between a CR and its LF, the
/// payloads from all `feed` calls followed by `finish()` equal the payloads of feeding the whole
/// stream at once.
@Test func chunkingDoesNotChangeTheEvents() throws {
    let input = streams.flatMap { stream in
        Gen<[Int]>.cutPoints(count: stream.bytes.count).map { (stream, $0) }
    }
    try forAll(input) { stream, cuts in
        let whole = parse([stream.bytes])
        let pieces = split(stream.bytes, at: cuts).map(Array.init)
        try ensureEqual(parse(pieces), whole, "chunked at \(cuts)")
    }
}

/// For any such stream, fed whole, the payloads are exactly the `data` values of the events that
/// have at least one `data` line, in order, with an event's data lines joined by a newline.
@Test func payloadsAreTheEventsData() throws {
    try forAll(streams) { stream in
        try ensureEqual(parse([stream.bytes]), stream.payloads)
    }
}
