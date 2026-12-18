// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import Foundation
import IntegerNumber
import Testing

@Suite struct BigIntAgainstInt64Tests {
    /// Operands within ±2³¹ so every product fits an `Int64`.
    @Test func arithmeticMatchesInt64() {
        var generator = SplitMix64(seed: 20)
        for _ in 0..<2_000 {
            let lhs = Int64(Int32.random(in: .min ... .max, using: &generator))
            let rhs = Int64(Int32.random(in: .min ... .max, using: &generator) >> Int32.random(in: 0..<31, using: &generator))
            let (bigL, bigR) = (BigInt(lhs), BigInt(rhs))
            #expect(bigL + bigR == BigInt(lhs + rhs))
            #expect(bigL - bigR == BigInt(lhs - rhs))
            #expect(bigL * bigR == BigInt(lhs * rhs))
            #expect(-bigL == BigInt(-lhs))
            #expect((bigL < bigR) == (lhs < rhs))
            #expect(bigL & bigR == BigInt(lhs & rhs))
            #expect(bigL | bigR == BigInt(lhs | rhs))
            #expect(bigL ^ bigR == BigInt(lhs ^ rhs))
            #expect(~bigL == BigInt(~lhs))
            #expect(bigL >> 7 == BigInt(lhs >> 7))
            #expect(bigL << 9 == BigInt(lhs << 9))
            #expect(bigL.signum() == BigInt(lhs.signum()))
            #expect(bigL.description == lhs.description)
            #expect(Int64(bigL) == lhs)
            if UInt.bitWidth == 64 {
                #expect(Array(bigL.words) == Array(Int64(lhs).words))
            }
            if rhs != 0 {
                #expect(bigL / bigR == BigInt(lhs / rhs))
                #expect(bigL % bigR == BigInt(lhs % rhs))
            }
        }
    }

    @Test func wordsAreMinimalTwosComplement() {
        #expect(BigInt(0).words == [0])
        #expect(BigInt(-1).words == [.max])
        #expect(BigInt(UInt.max).words == [.max, 0])
        #expect((-(BigInt(1) << UInt.bitWidth)).words == [0, .max])
        #expect(BigInt(Int.min).words == [UInt(1) << (UInt.bitWidth - 1)])
        #expect(Int(BigInt(Int.min)) == .min)
    }

    @Test func largeBitwiseUsesInfiniteSignExtension() {
        let big = BigInt(1) << 130
        #expect(-1 & big == big)
        #expect((-big) >> 130 == -1)
        #expect((-big - 1) >> 130 == -2)
        #expect(BigInt(-1) >> 1_000 == -1)
        #expect(~(-big) == big - 1)
    }

    @Test func negativeZeroIsZero() {
        #expect(BigInt(isNegative: true, magnitude: 0) == 0)
        #expect(-BigInt(0) == 0)
        #expect(!(-BigInt(0)).isNegative)
    }

    @Test func divisionByZeroIsTotal() {
        #expect(BigInt(-42) / 0 == 0)
        #expect(BigInt(-42) % 0 == -42)
        #expect(BigInt(-42).divided(by: 0) == .failure(.divisionByZero))
    }

    @Test func euclideanDivision() {
        #expect(BigInt(-7).euclideanDivided(by: 2) == .success(QuotientAndRemainder(quotient: -4, remainder: 1)))
    }

    @Test func extendedGCDOnLargeValues() {
        let lhs = decimal("123456789012345678901234567890123456789")
        let rhs = decimal("-987654321098765432109876543210987")
        let bezout = lhs.extendedGCD(rhs)
        #expect(lhs * bezout.x + rhs * bezout.y == bezout.gcd)
        #expect(bezout.gcd == BigInt(lhs.gcd(rhs)))
    }

    @Test func ringLawsOnLargeValues() {
        var generator = SplitMix64(seed: 21)
        func signed(_ magnitude: BigUInt) -> BigInt {
            BigInt(isNegative: Bool.random(using: &generator), magnitude: magnitude)
        }
        for _ in 0..<300 {
            let a = signed(.edgy(maxLimbs: 8, using: &generator))
            let b = signed(.edgy(maxLimbs: 8, using: &generator))
            let c = signed(.edgy(maxLimbs: 8, using: &generator))
            #expect((a + b) + c == a + (b + c))
            #expect(a * (b + c) == a * b + a * c)
            #expect(a - b == -(b - a))
            #expect(a + -a == 0)
            let (quotient, remainder) = a.quotientAndRemainder(dividingBy: b)
            #expect(quotient * b + remainder == a)
            #expect(b.isZero || remainder.magnitude < b.magnitude)
        }
    }

    @Test func text() {
        #expect(BigInt("-1267650600228229401496703205376") == -BigInt(BigUInt(2).power(100)))
        #expect(BigInt("+5") == 5)
        #expect(BigInt("-") == nil)
        #expect(BigInt("--5") == nil)
        #expect(BigInt("-+5") == nil)
        #expect(BigInt(-255).string(radix: 16) == "-ff")
        #expect(String(BigInt(-255), radix: 16) == "-ff")
        #expect(BigInt(-3.9) == -3)
        #expect(BigInt(exactly: -0x1p80 as Double) == -(BigInt(1) << 80))
    }

    @Test func codable() throws {
        let value = BigInt(-12_345_678_901_234)
        let data = try JSONEncoder().encode(value)
        #expect(try JSONDecoder().decode(BigInt.self, from: data) == value)
    }

    @Test func sumAndProductMonoids() {
        let values = (1...30).map { BigInt($0) }
        #expect(mconcat(values.map(NumericMonoid<BigInt>.Sum.init)).rawValue == 465)
        #expect(mconcat(values.map(NumericMonoid<BigInt>.Product.init)).rawValue == decimal("265252859812191058636308480000000"))
        #expect(mconcat([NumericMonoid<BigUInt>.Product]()).rawValue == 1)
    }

    @Test func strides() {
        #expect(Array(BigInt(-2)...BigInt(2)) == [-2, -1, 0, 1, 2])
        #expect(BigUInt(3).distance(to: 1) == -2)
        #expect(BigUInt(3).advanced(by: -5) == 0)
    }
}
