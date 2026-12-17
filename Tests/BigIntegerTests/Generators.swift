// SPDX-License-Identifier: Apache-2.0

@testable import BigInteger
import Testing

extension BigUInt {
    /// A value of up to `maxLimbs` limbs, biased toward the limbs that break carries and
    /// Algorithm D's estimate: 0, 1, all ones, the top bit alone.
    static func edgy(maxLimbs: Int, using generator: inout SplitMix64) -> BigUInt {
        let count = Int.random(in: 0...maxLimbs, using: &generator)
        var limbs: [UInt] = []
        for _ in 0..<count {
            switch Int.random(in: 0..<6, using: &generator) {
            case 0: limbs.append(0)
            case 1: limbs.append(1)
            case 2: limbs.append(.max)
            case 3: limbs.append(1 << (UInt.bitWidth - 1))
            case 4: limbs.append(.max - 1)
            default: limbs.append(UInt(truncatingIfNeeded: generator.next()))
            }
        }
        return BigUInt(words: limbs)
    }
}

/// Parses a hex literal; records an issue (and gives 0) if the literal is malformed.
func hex(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) -> BigUInt {
    guard let value = BigUInt(hex: text) else {
        Issue.record("Not hex: \(text)", sourceLocation: sourceLocation)
        return 0
    }
    return value
}

/// Parses a decimal literal; records an issue (and gives 0) if the literal is malformed.
func decimal(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) -> BigInt {
    guard let value = BigInt(text) else {
        Issue.record("Not decimal: \(text)", sourceLocation: sourceLocation)
        return 0
    }
    return value
}
