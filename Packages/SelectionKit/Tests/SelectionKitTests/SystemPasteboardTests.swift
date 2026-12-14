import AppKit
import Testing

@testable import SelectionKit

@MainActor
@Suite struct SystemPasteboardTests {
    private func makeBoard() -> NSPasteboard {
        NSPasteboard(name: NSPasteboard.Name("SelectionKitTests-\(UUID().uuidString)"))
    }

    private static func type(_ raw: String) -> NSPasteboard.PasteboardType {
        NSPasteboard.PasteboardType(raw)
    }

    private func writeTwoItems(to board: NSPasteboard) {
        board.clearContents()
        let first = NSPasteboardItem()
        first.setData(Data("hello".utf8), forType: Self.type("public.utf8-plain-text"))
        first.setData(Data("{\\rtf1 hello}".utf8), forType: Self.type("public.rtf"))
        let second = NSPasteboardItem()
        second.setData(Data([0x89, 0x50, 0x4E, 0x47, 0x00, 0x01]), forType: .png)
        second.setData(Data("custom".utf8), forType: Self.type("com.paraphrasely.test"))
        board.writeObjects([first, second])
    }

    @Test func snapshotAndRestoreRoundTripsEveryItemAndType() {
        let board = makeBoard()
        defer { board.releaseGlobally() }
        let client = SystemPasteboard(board)
        writeTwoItems(to: board)

        let before = client.snapshot()
        #expect(before.items.count == 2)
        // The system may add derived types, so check for at least the ones written.
        let firstTypes = Set(before.items[0].map(\.type))
        let secondTypes = Set(before.items[1].map(\.type))
        #expect(firstTypes.isSuperset(of: ["public.utf8-plain-text", "public.rtf"]))
        #expect(secondTypes.isSuperset(of: ["public.png", "com.paraphrasely.test"]))

        #expect(client.setString("overwritten"))
        #expect(client.string() == "overwritten")
        #expect(client.snapshot() != before)

        client.restore(before)
        #expect(client.snapshot() == before)
        #expect(client.string() == "hello")
    }

    @Test func stringRoundTrips() {
        let board = makeBoard()
        defer { board.releaseGlobally() }
        let client = SystemPasteboard(board)
        #expect(client.setString("héllo wörld"))
        #expect(client.string() == "héllo wörld")
    }

    @Test func changeCountIncreasesOnWrites() {
        let board = makeBoard()
        defer { board.releaseGlobally() }
        let client = SystemPasteboard(board)
        let start = client.changeCount
        _ = client.setString("a")
        let afterSet = client.changeCount
        #expect(afterSet > start)
        client.restore(PasteboardSnapshot(items: []))
        #expect(client.changeCount > afterSet)
    }

    @Test func emptySnapshotRestoresToEmptyBoard() {
        let board = makeBoard()
        defer { board.releaseGlobally() }
        let client = SystemPasteboard(board)
        let empty = client.snapshot()
        #expect(empty.items.isEmpty)

        _ = client.setString("something")
        client.restore(empty)
        #expect(client.snapshot().items.isEmpty)
        #expect(client.string() == nil)
    }
}
