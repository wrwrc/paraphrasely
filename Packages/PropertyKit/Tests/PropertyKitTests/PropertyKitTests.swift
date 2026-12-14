import Testing

@testable import PropertyKit

private final class Counter {
    var value = 0
}

@Suite struct SeededGeneratorTests {
    @Test func sameSeedSameSequence() {
        var a = SeededGenerator(seed: 42)
        var b = SeededGenerator(seed: 42)
        #expect((0..<50).map { _ in a.next() } == (0..<50).map { _ in b.next() })
    }

    @Test func differentSeedsDiffer() {
        var a = SeededGenerator(seed: 1)
        var b = SeededGenerator(seed: 2)
        #expect((0..<8).map { _ in a.next() } != (0..<8).map { _ in b.next() })
    }

    @Test func splitMix64ReferenceValues() {
        var g = SeededGenerator(seed: 0)
        #expect(g.next() == 0xE220_A839_7B1D_CDAF)
        #expect(g.next() == 0x6E78_9E6A_A1B9_65F4)
        #expect(g.next() == 0x06C4_5D18_8009_454F)
    }

    @Test func intStaysInRangeAndHitsBothEnds() {
        var g = SeededGenerator(seed: 7)
        let gen = Gen<Int>.int(in: -3...4)
        let drawn = (0..<500).map { _ in gen.generate(using: &g) }
        #expect(drawn.allSatisfy { (-3...4).contains($0) })
        #expect(drawn.contains(-3))
        #expect(drawn.contains(4))
    }

    @Test func fullRangeIntDoesNotTrap() {
        var g = SeededGenerator(seed: 9)
        let gen = Gen<Int>.int(in: Int.min...Int.max)
        for _ in 0..<20 { _ = gen.generate(using: &g) }
    }

    @Test func textGeneratorsAreDeterministic() {
        var a = SeededGenerator(seed: 5)
        var b = SeededGenerator(seed: 5)
        let gen = Gen<String>.words(count: 3...20)
        for _ in 0..<20 {
            #expect(gen.generate(using: &a) == gen.generate(using: &b))
        }
    }

    @Test func alphabetsProduceExpectedKinds() {
        var g = SeededGenerator(seed: 11)
        let combining = Gen<Character>.combining.generate(using: &g)
        #expect(combining.unicodeScalars.count == 2)
        for _ in 0..<50 {
            #expect(Gen<Character>.digit.generate(using: &g).isNumber)
            #expect(Gen<Character>.asciiLetter.generate(using: &g).isLetter)
        }
        let text = Gen<String>.text(length: 200...200).generate(using: &g)
        #expect(!text.isEmpty)
    }

    @Test func optionalYieldsBothCases() {
        var g = SeededGenerator(seed: 3)
        let drawn = (0..<200).map { _ in Gen<Int>.int(in: 0...1).optional.generate(using: &g) }
        #expect(drawn.contains { $0 == nil })
        #expect(drawn.contains { $0 != nil })
    }
}

@Suite struct ChunkingTests {
    @Test func splitThenJoinReturnsInput() throws {
        try forAll(
            Gen<String>.text(length: 0...60).flatMap { text in
                let bytes = Array(text.utf8)
                return Gen<[Int]>.cutPoints(count: bytes.count).map { (bytes, $0) }
            }
        ) { bytes, cuts in
            let pieces = split(bytes, at: cuts)
            try ensureEqual(Array(pieces.joined()), bytes)
            try ensureEqual(pieces.count, cuts.count + 1)
        }
    }

    @Test func cutPointsAreSortedUniqueAndInRange() throws {
        try forAll(
            Gen<Int>.int(in: 0...30).flatMap { n in Gen<[Int]>.cutPoints(count: n).map { (n, $0) } }
        ) {
            n, cuts in
            try ensure(cuts == Array(Set(cuts)).sorted(), "not sorted/unique: \(cuts)")
            try ensure(cuts.allSatisfy { (0...n).contains($0) }, "out of range: \(cuts)")
        }
    }

    @Test func cutPointsCoverNoneAndEvery() {
        var g = SeededGenerator(seed: 1)
        let drawn = (0..<200).map { _ in Gen<[Int]>.cutPoints(count: 6).generate(using: &g) }
        #expect(drawn.contains([]))
        #expect(drawn.contains(Array(0...6)))
    }
}

@Suite struct ConfigTests {
    @Test func defaultsWithNoEnvironment() throws {
        let r = try PropertyConfig.resolve(environment: [:], seed: nil, cases: 100)
        #expect(r.seed == PropertyConfig.defaultSeed)
        #expect(r.cases == PropertyConfig.defaultCases)
        #expect(PropertyConfig.defaultCases == 100)
    }

    @Test func parsesDecimalAndHexSeeds() throws {
        let env = { (v: String) in ["PARAPHRASELY_PROPERTY_SEED": v] }
        #expect(
            try PropertyConfig.resolve(environment: env("12345"), seed: nil, cases: 1).seed == 12345
        )
        #expect(
            try PropertyConfig.resolve(environment: env("0xff"), seed: nil, cases: 1).seed == 255)
        #expect(
            try PropertyConfig.resolve(environment: env("0X1A2B3C4D5E6F7788"), seed: nil, cases: 1)
                .seed
                == 0x1A2B_3C4D_5E6F_7788)
    }

    @Test func seedArgumentBeatsEnvironment() throws {
        let r = try PropertyConfig.resolve(
            environment: ["PARAPHRASELY_PROPERTY_SEED": "9"], seed: 4, cases: 1)
        #expect(r.seed == 4)
    }

    @Test func casesEnvironmentOverridesArgument() throws {
        let r = try PropertyConfig.resolve(
            environment: ["PARAPHRASELY_PROPERTY_CASES": "2500"], seed: nil, cases: 10)
        #expect(r.cases == 2500)
    }

    @Test func badValuesThrow() {
        for env in [
            ["PARAPHRASELY_PROPERTY_SEED": "banana"],
            ["PARAPHRASELY_PROPERTY_SEED": "0xZZ"],
            ["PARAPHRASELY_PROPERTY_SEED": "-1"],
            ["PARAPHRASELY_PROPERTY_CASES": "abc"],
            ["PARAPHRASELY_PROPERTY_CASES": "0"],
            ["PARAPHRASELY_PROPERTY_CASES": "-5"],
        ] {
            #expect(throws: PropertyConfigurationError.self) {
                try PropertyConfig.resolve(environment: env, seed: nil, cases: 10)
            }
        }
        #expect(throws: PropertyConfigurationError.self) {
            try PropertyConfig.resolve(environment: [:], seed: nil, cases: 0)
        }
    }

    @Test func hexIsSixteenUppercaseDigits() {
        #expect(PropertyConfig.hex(0xAB) == "0x00000000000000AB")
        #expect(PropertyConfig.hex(0x1A2B_3C4D_5E6F_7788) == "0x1A2B3C4D5E6F7788")
    }
}

@Suite struct ForAllTests {
    @Test func passingPropertyRunsExactlyNCases() throws {
        var count = 0
        try forAll(Gen<Int>.int(in: 0...10), cases: 37, seed: 1, environment: [:]) { _ in count += 1
        }
        #expect(count == 37)
    }

    @Test func casesAreReproducibleFromSeed() throws {
        var first: [Int] = []
        var second: [Int] = []
        try forAll(Gen<Int>.int(in: 0...1_000_000), cases: 20, seed: 77, environment: [:]) {
            first.append($0)
        }
        try forAll(Gen<Int>.int(in: 0...1_000_000), cases: 20, seed: 77, environment: [:]) {
            second.append($0)
        }
        #expect(first == second)
        #expect(Set(first).count > 1)
    }

    private func failingRun(seed: UInt64) -> PropertyFailure? {
        var seen = 0
        do {
            try forAll(
                Gen<Int>.int(in: 0...9), cases: 100, seed: seed, name: "demo()", environment: [:]
            ) { _ in
                seen += 1
                if seen == 17 {
                    throw PropertyViolation(message: "boom", fileID: "X/Y.swift", line: 3)
                }
            }
        } catch let failure as PropertyFailure {
            return failure
        } catch {
            return nil
        }
        return nil
    }

    @Test func failureReportsEverything() throws {
        let failure = try #require(failingRun(seed: 0x1A2B_3C4D_5E6F_7788))
        let text = failure.description
        #expect(failure.caseNumber == 17)
        #expect(text.contains("Property 'demo()' failed at case 17 of 100"))
        #expect(text.contains("(seed 0x1A2B3C4D5E6F7788)"))
        #expect(text.contains("Input: \(failure.input)"))
        #expect(text.contains("Reason: boom (X/Y.swift:3)"))
        #expect(
            text.contains(
                "Reproduce: PARAPHRASELY_PROPERTY_SEED=0x1A2B3C4D5E6F7788 scripts/test.sh"))
        #expect(text.contains("ForAll") || text.contains("PropertyKitTests"))
    }

    @Test func environmentOverridesCasesAndSeedThroughForAll() throws {
        var count = 0
        try forAll(
            Gen<Int>.int(in: 0...9), cases: 5, seed: 1,
            environment: ["PARAPHRASELY_PROPERTY_CASES": "23"]
        ) { _ in count += 1 }
        #expect(count == 23)

        func run(_ env: [String: String]) -> [Int] {
            var seen: [Int] = []
            try? forAll(Gen<Int>.int(in: 0...1_000_000), cases: 10, environment: env) {
                seen.append($0)
            }
            return seen
        }
        let a = run(["PARAPHRASELY_PROPERTY_SEED": "0x2A"])
        #expect(a == run(["PARAPHRASELY_PROPERTY_SEED": "42"]))
        #expect(a != run(["PARAPHRASELY_PROPERTY_SEED": "43"]))
        #expect(throws: PropertyConfigurationError.self) {
            try forAll(Gen<Int>.int(in: 0...1), environment: ["PARAPHRASELY_PROPERTY_CASES": "x"]) {
                _ in
            }
        }
    }

    @Test func rerunWithSameSeedFailsIdentically() throws {
        let a = try #require(failingRun(seed: 99))
        let b = try #require(failingRun(seed: 99))
        #expect(a.caseNumber == b.caseNumber)
        #expect(a.input == b.input)
        #expect(a.description == b.description)
    }

    @Test func longInputIsTruncated() {
        let failure = PropertyFailure(
            name: "n", caseNumber: 1, totalCases: 1, seed: 1,
            input: String(repeating: "x", count: 5000),
            error: PropertyViolation(message: "m", fileID: "f", line: 1),
            fileID: "f", line: 1)
        #expect(failure.input.count < 2200)
        #expect(failure.input.contains("truncated"))
    }

    @Test func ensureEqualShowsBothValues() {
        do {
            try ensureEqual(1, 2, "numbers")
            Issue.record("expected a throw")
        } catch {
            let text = String(describing: error)
            #expect(text.contains("numbers"))
            #expect(text.contains("expected 2, got 1"))
            #expect(text.contains("PropertyKitTests.swift:"))
        }
    }

    @MainActor
    @Test func asyncOverloadWorksFromMainActorWithNonSendableState() async throws {
        let counter = Counter()
        try await forAll(Gen<Int>.int(in: 0...5), cases: 12, seed: 3, environment: [:]) { _ in
            await Task.yield()
            counter.value += 1
        }
        #expect(counter.value == 12)
    }

    @MainActor
    @Test func syncClosureInAsyncContextIsUnambiguous() async throws {
        let counter = Counter()
        try forAll(Gen<Int>.int(in: 0...5), cases: 5, seed: 3, environment: [:]) { _ in
            counter.value += 1
        }
        try await forAll(Gen<Int>.int(in: 0...5), cases: 5, seed: 3, environment: [:]) { _ in
            await Task.yield()
            counter.value += 1
        }
        #expect(counter.value == 10)
    }

    @Test func zipAndFrequencyWork() throws {
        try forAll(
            zip(Gen<Int>.int(in: 0...3), Gen<Bool>.bool, Gen<Double>.double(in: 0...1)), cases: 50,
            seed: 2
        ) { a, _, c in
            try ensure((0...3).contains(a) && (0.0...1.0).contains(c), "out of range")
        }
        try forAll(
            Gen<Int>.frequency([(1, .constant(1)), (3, .constant(2))]), seed: 2, environment: [:]
        ) {
            try ensure($0 == 1 || $0 == 2, "bad")
        }
    }
}
