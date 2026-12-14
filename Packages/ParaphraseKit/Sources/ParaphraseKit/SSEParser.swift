import Foundation

/// An incremental server-sent-events parser. Feed it bytes as they arrive; it returns the `data`
/// payload of each event that completed. Lines end in `\n`, `\r\n` or `\r`; comment lines and
/// fields other than `data` are ignored; an event with several `data:` lines joins them with `\n`.
/// Bytes are buffered until a whole line is present, so a multibyte UTF-8 character split across
/// chunks is decoded intact.
struct SSEParser {
    private var buffer: [UInt8] = []
    private var dataLines: [String] = []

    init() {}

    /// Adds bytes and returns the payloads of the events they completed.
    mutating func feed(_ bytes: some Sequence<UInt8>) -> [String] {
        buffer.append(contentsOf: bytes)
        var events: [String] = []
        var start = 0
        var index = 0
        while index < buffer.count {
            let byte = buffer[index]
            guard byte == 0x0A || byte == 0x0D else {
                index += 1
                continue
            }
            var next = index + 1
            if byte == 0x0D {
                // A lone CR at the end may be the first half of CRLF: wait for the next byte.
                if next >= buffer.count { break }
                if buffer[next] == 0x0A { next += 1 }
            }
            handleLine(buffer[start..<index], into: &events)
            start = next
            index = next
        }
        buffer.removeFirst(start)
        return events
    }

    /// Call when the stream ends: processes an unterminated last line and dispatches an event
    /// that was not closed by a blank line.
    mutating func finish() -> [String] {
        var events: [String] = []
        // A CR held back at the end of the stream was a line terminator after all.
        if buffer.last == 0x0D { buffer.removeLast() }
        if !buffer.isEmpty {
            handleLine(buffer[...], into: &events)
            buffer.removeAll()
        }
        handleLine([], into: &events)
        return events
    }

    private mutating func handleLine(_ line: ArraySlice<UInt8>, into events: inout [String]) {
        if line.isEmpty {
            if !dataLines.isEmpty {
                events.append(dataLines.joined(separator: "\n"))
                dataLines.removeAll()
            }
            return
        }
        if line.first == 0x3A { return }  // ":" comment
        let text = String(decoding: line, as: UTF8.self)
        let field: Substring
        var value: Substring
        if let colon = text.firstIndex(of: ":") {
            field = text[..<colon]
            value = text[text.index(after: colon)...]
            if value.first == " " { value = value.dropFirst() }
        } else {
            field = text[...]
            value = ""
        }
        if field == "data" { dataLines.append(String(value)) }
    }
}
