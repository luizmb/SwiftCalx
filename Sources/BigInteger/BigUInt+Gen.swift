// SPDX-License-Identifier: Apache-2.0

import DataStructure

// Random big integers as FP `Gen`s: descriptions `(inout R) -> BigUInt` (or `BigInt`) that draw only from the
// generator they're run with. Same seed, same values; nothing here reaches for system entropy.
//
//     var rng = SplitMix64(seed: 42)
//     let secret = Gen.bigUInt(bitCount: 256).runInPlace(&rng)
//
// Each is the matching `BigUInt.random(…, using:)` as a value, so they compose with `map`,
// `flatMap`, `zip` and `array(ofCount:)`.

public extension Stateful where S: RandomNumberGenerator & Sendable {
    /// A uniformly random `BigUInt` with at most `bitCount` bits: in `0 ..< 2^bitCount`.
    static func bigUInt(bitCount: Int) -> Gen<S, BigUInt> where A == BigUInt {
        Gen<S, BigUInt> { rng in BigUInt.random(bitCount: bitCount, using: &rng) }
    }

    /// A uniformly random `BigUInt` in `0 ..< bound`; always `0` when `bound` is zero.
    static func bigUInt(below bound: BigUInt) -> Gen<S, BigUInt> where A == BigUInt {
        Gen<S, BigUInt> { rng in BigUInt.random(below: bound, using: &rng) }
    }

    /// A uniformly random `BigUInt` in `range`.
    static func bigUInt(in range: ClosedRange<BigUInt>) -> Gen<S, BigUInt> where A == BigUInt {
        Gen<S, BigUInt> { rng in BigUInt.random(in: range, using: &rng) }
    }

    /// A uniformly random `BigUInt` in `range`; `range.lowerBound` when it's empty.
    static func bigUInt(in range: Range<BigUInt>) -> Gen<S, BigUInt> where A == BigUInt {
        Gen<S, BigUInt> { rng in BigUInt.random(in: range, using: &rng) }
    }

    /// A uniformly random `BigInt` in `range`: `Gen.int(in:)` for big integers.
    static func bigInt(in range: ClosedRange<BigInt>) -> Gen<S, BigInt> where A == BigInt {
        Gen<S, BigInt> { rng in BigInt.random(in: range, using: &rng) }
    }

    /// A uniformly random `BigInt` in `range`; `range.lowerBound` when it's empty.
    static func bigInt(in range: Range<BigInt>) -> Gen<S, BigInt> where A == BigInt {
        Gen<S, BigInt> { rng in BigInt.random(in: range, using: &rng) }
    }
}
