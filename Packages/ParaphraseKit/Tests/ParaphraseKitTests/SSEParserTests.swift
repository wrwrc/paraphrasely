import Foundation
import Testing

@testable import ParaphraseKit

private func parse(_ chunks: [String]) -> [String] {
    var parser = SSEParser()
    return chunks.flatMap { parser.feed(Array($0.utf8)) }
}

@Test func parsesSimpleEvents() {
    #expect(parse(["data: one\n\ndata: two\n\n"]) == ["one", "two"])
}

@Test func handlesCRLFAndLoneCR() {
    #expect(parse(["data: a\r\n\r\ndata: b\r\rdata: c\n\n"]) == ["a", "b", "c"])
}

@Test func crlfSplitBetweenChunks() {
    #expect(parse(["data: a\r", "\n\r", "\ndata: b\n\n"]) == ["a", "b"])
}

@Test func joinsMultipleDataLines() {
    #expect(parse(["data: a\ndata: b\ndata\n\n"]) == ["a\nb\n"])
}

@Test func ignoresCommentsAndOtherFields() {
    #expect(parse([": keep-alive\n\nevent: x\nid: 1\ndata: hi\n: more\n\n"]) == ["hi"])
}

@Test func dataWithoutSpaceAfterColon() {
    #expect(parse(["data:{\"a\":1}\n\n"]) == ["{\"a\":1}"])
}

@Test func partialLinesAcrossChunks() {
    #expect(parse(["da", "ta: hel", "lo\n", "\n"]) == ["hello"])
}

@Test func multibyteCharacterSplitAcrossChunks() {
    let bytes = Array("data: 說\n\n".utf8)
    var parser = SSEParser()
    var events: [String] = []
    for byte in bytes { events += parser.feed([byte]) }
    #expect(events == ["說"])
}

@Test func finishFlushesUnterminatedEvent() {
    var parser = SSEParser()
    #expect(parser.feed(Array("data: tail".utf8)).isEmpty)
    #expect(parser.finish() == ["tail"])
    #expect(parser.finish().isEmpty)
}

@Test func lineEndingInALoneCRAtTheEndOfTheStreamIsComplete() {
    var parser = SSEParser()
    #expect(parser.feed(Array("data: x\r".utf8)) == [])
    #expect(parser.finish() == ["x"])
}
