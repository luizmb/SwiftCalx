// SPDX-License-Identifier: Apache-2.0

import IntegerNumber
import Testing

@Suite struct DivisionTests {
    @Test func dividesTruncatingTowardZero() {
        #expect(17.divided(by: 5) == .success(QuotientAndRemainder(quotient: 3, remainder: 2)))
        #expect((-17).divided(by: 5) == .success(QuotientAndRemainder(quotient: -3, remainder: -2)))
    }

    @Test func divisionByZeroIsAnError() {
        #expect(17.divided(by: 0) == .failure(.divisionByZero))
        #expect(UInt8(3).divided(by: 0) == .failure(.divisionByZero))
    }

    @Test func minDividedByMinusOneOverflows() {
        #expect(Int.min.divided(by: -1) == .failure(.overflow))
        #expect(Int8.min.divided(by: -1) == .failure(.overflow))
    }

    @Test func euclideanRemainderIsNeverNegative() {
        #expect((-7).euclideanDivided(by: 2) == .success(QuotientAndRemainder(quotient: -4, remainder: 1)))
        #expect((-7).euclideanDivided(by: -2) == .success(QuotientAndRemainder(quotient: 4, remainder: 1)))
        #expect(7.euclideanDivided(by: -2) == .success(QuotientAndRemainder(quotient: -3, remainder: 1)))
        #expect(7.euclideanDivided(by: 2) == .success(QuotientAndRemainder(quotient: 3, remainder: 1)))
    }

    @Test func euclideanDivisionReconstructsTheDividend() {
        var generator = SplitMix64(seed: 1)
        for _ in 0..<1_000 {
            let dividend = Int.random(in: -1_000_000...1_000_000, using: &generator)
            let divisor = Int.random(in: -1_000...1_000, using: &generator)
            guard case let .success(division) = dividend.euclideanDivided(by: divisor) else {
                #expect(divisor == 0)
                continue
            }
            #expect(division.quotient * divisor + division.remainder == dividend)
            #expect((0..<abs(divisor)).contains(division.remainder))
        }
    }
}

@Suite struct GCDTests {
    @Test func knownValues() {
        #expect(12.gcd(-18) == 6)
        #expect(0.gcd(0) == 0)
        #expect(0.gcd(-5) == 5)
        #expect(UInt8(255).gcd(85) == 85)
    }

    @Test func minMagnitudeDoesNotOverflow() {
        #expect(Int.min.gcd(0) == UInt(Int.max) + 1)
    }

    @Test func extendedGCDGivesBezoutCoefficients() {
        let bezout = 240.extendedGCD(46)
        #expect(bezout == BezoutIdentity(gcd: 2, x: -9, y: 47))
    }

    @Test func bezoutIdentityHolds() {
        var generator = SplitMix64(seed: 2)
        for _ in 0..<1_000 {
            let lhs = Int.random(in: -1_000_000...1_000_000, using: &generator)
            let rhs = Int.random(in: -1_000_000...1_000_000, using: &generator)
            let bezout = lhs.extendedGCD(rhs)
            #expect(lhs * bezout.x + rhs * bezout.y == bezout.gcd)
            #expect(UInt(bezout.gcd) == lhs.gcd(rhs))
        }
    }

    @Test func worksGenericallyOverTheProtocol() {
        func reduced<N: ℤ>(_ numerator: N, _ denominator: N) -> (N, N) {
            let divisor = N(numerator.gcd(denominator))
            return (numerator / divisor, denominator / divisor)
        }
        #expect(reduced(84, 36) == (7, 3))
        #expect(reduced(UInt16(84), 36) == (7, 3))
    }
}
