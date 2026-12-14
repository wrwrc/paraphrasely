/// A deterministic generator of values of type `Value`.
///
/// A `Gen` draws everything from the `SeededGenerator` it is handed, so the same generator state
/// always yields the same value.
public struct Gen<Value>: Sendable {
    private let run: @Sendable (inout SeededGenerator) -> Value

    /// Wraps a function that produces a value from a generator.
    public init(_ run: @escaping @Sendable (inout SeededGenerator) -> Value) {
        self.run = run
    }

    /// Draws one value, advancing `generator`.
    public func generate(using generator: inout SeededGenerator) -> Value {
        run(&generator)
    }

    /// A generator of `transform` applied to each value.
    public func map<U>(_ transform: @escaping @Sendable (Value) -> U) -> Gen<U> {
        Gen<U> { g in transform(self.run(&g)) }
    }

    /// A generator that draws a value, then draws from the generator `transform` returns for it.
    public func flatMap<U>(_ transform: @escaping @Sendable (Value) -> Gen<U>) -> Gen<U> {
        Gen<U> { g in transform(self.run(&g)).run(&g) }
    }
}

/// Carries an immutable, never-mutated value into a `@Sendable` closure.
struct Immutable<T>: @unchecked Sendable {
    let value: T
}

// MARK: - Combinators

extension Gen {
    /// Always `value`.
    public static func constant(_ value: Value) -> Gen<Value> {
        let box = Immutable(value: value)
        return Gen { _ in box.value }
    }

    /// A uniformly chosen element of `elements`, which must not be empty.
    public static func element(of elements: [Value]) -> Gen<Value> {
        precondition(!elements.isEmpty, "Gen.element(of:) needs at least one element")
        let box = Immutable(value: elements)
        return Gen { g in box.value[g.uniform(in: 0...(box.value.count - 1))] }
    }

    /// A uniformly chosen generator from `gens`, which must not be empty.
    public static func oneOf(_ gens: [Gen<Value>]) -> Gen<Value> {
        precondition(!gens.isEmpty, "Gen.oneOf needs at least one generator")
        return Gen { g in gens[g.uniform(in: 0...(gens.count - 1))].run(&g) }
    }

    /// A generator chosen with probability proportional to its positive weight.
    public static func frequency(_ pairs: [(Int, Gen<Value>)]) -> Gen<Value> {
        precondition(!pairs.isEmpty, "Gen.frequency needs at least one pair")
        precondition(pairs.allSatisfy { $0.0 > 0 }, "Gen.frequency weights must be positive")
        let total = pairs.reduce(0) { $0 + $1.0 }
        return Gen { g in
            var pick = g.uniform(in: 0...(total - 1))
            for (weight, gen) in pairs {
                if pick < weight { return gen.run(&g) }
                pick -= weight
            }
            return pairs[pairs.count - 1].1.run(&g)
        }
    }

    /// An array whose length is drawn uniformly from `count`.
    public func array(count: ClosedRange<Int>) -> Gen<[Value]> {
        precondition(count.lowerBound >= 0, "array length must not be negative")
        return Gen<[Value]> { g in
            let n = g.uniform(in: count)
            var result: [Value] = []
            result.reserveCapacity(n)
            for _ in 0..<n { result.append(self.run(&g)) }
            return result
        }
    }

    /// `nil` about one time in four, otherwise a value.
    public var optional: Gen<Value?> {
        Gen<Value?> { g in
            if g.uniform(in: 0...3) == 0 { return nil }
            return self.run(&g)
        }
    }
}

/// A generator of pairs, drawing the first component first.
public func zip<A, B>(_ a: Gen<A>, _ b: Gen<B>) -> Gen<(A, B)> {
    Gen { g in
        let x = a.generate(using: &g)
        let y = b.generate(using: &g)
        return (x, y)
    }
}

/// A generator of triples, drawing the components in order.
public func zip<A, B, C>(_ a: Gen<A>, _ b: Gen<B>, _ c: Gen<C>) -> Gen<(A, B, C)> {
    Gen { g in
        let x = a.generate(using: &g)
        let y = b.generate(using: &g)
        let z = c.generate(using: &g)
        return (x, y, z)
    }
}

// MARK: - Scalars

extension Gen where Value == Int {
    /// A uniformly distributed integer in `range`.
    public static func int(in range: ClosedRange<Int>) -> Gen<Int> {
        Gen { g in g.uniform(in: range) }
    }
}

extension Gen where Value == UInt32 {
    /// A uniformly distributed `UInt32` in `range`.
    public static func uint32(in range: ClosedRange<UInt32>) -> Gen<UInt32> {
        Gen { g in
            UInt32(g.uniform(in: UInt64(range.lowerBound)...UInt64(range.upperBound)))
        }
    }
}

extension Gen where Value == Double {
    /// A Double in `range`, uniform over 53-bit steps (the upper bound is reachable only by
    /// rounding).
    public static func double(in range: ClosedRange<Double>) -> Gen<Double> {
        precondition(
            range.lowerBound.isFinite && range.upperBound.isFinite,
            "Gen.double(in:) needs finite bounds")
        return Gen { g in
            let unit = Double(g.next() >> 11) / 9_007_199_254_740_992.0
            let value = range.lowerBound + unit * (range.upperBound - range.lowerBound)
            return min(max(value, range.lowerBound), range.upperBound)
        }
    }
}

extension Gen where Value == Bool {
    /// A fair coin.
    public static var bool: Gen<Bool> {
        Gen { g in g.next() >> 63 == 1 }
    }
}
