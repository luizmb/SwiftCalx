// SPDX-License-Identifier: Apache-2.0

@testable import BigInteger
import Foundation
import IntegerNumber
import Testing

@Suite struct BigUIntAgainstUInt64Tests {
    /// Operands below 2³² so every product fits a `UInt64`.
    @Test func arithmeticMatchesUInt64() {
        var generator = SplitMix64(seed: 10)
        for _ in 0..<2_000 {
            let lhs = UInt64(UInt32.random(in: 0...UInt32.max, using: &generator))
            let rhs = UInt64(UInt32.random(in: 0...UInt32.max, using: &generator) >> UInt32.random(in: 0..<32, using: &generator))
            let (bigL, bigR) = (BigUInt(lhs), BigUInt(rhs))
            #expect(bigL + bigR == BigUInt(lhs + rhs))
            #expect(bigL * bigR == BigUInt(lhs * rhs))
            #expect(bigL - bigR == BigUInt(lhs >= rhs ? lhs - rhs : 0))
            #expect((bigL < bigR) == (lhs < rhs))
            #expect(bigL & bigR == BigUInt(lhs & rhs))
            #expect(bigL | bigR == BigUInt(lhs | rhs))
            #expect(bigL ^ bigR == BigUInt(lhs ^ rhs))
            #expect(bigL << 17 == BigUInt(lhs << 17))
            #expect(bigL >> 5 == BigUInt(lhs >> 5))
            #expect(bigL.description == lhs.description)
            #expect(bigL.trailingZeroBitCount == (lhs == 0 ? UInt.bitWidth : lhs.trailingZeroBitCount))
            if rhs != 0 {
                #expect(bigL / bigR == BigUInt(lhs / rhs))
                #expect(bigL % bigR == BigUInt(lhs % rhs))
            }
        }
    }

    @Test func conversionsRoundTrip() {
        #expect(UInt64(BigUInt(UInt64.max)) == .max)
        #expect(BigUInt(exactly: -1) == nil)
        #expect(BigUInt(Int(-5)) == 0)
        #expect(BigUInt(truncatingIfNeeded: Int8(-1)) == BigUInt(UInt.max))
        #expect(Int(exactly: BigUInt(1) << 70) == nil)
        #expect(BigUInt(1) << UInt.bitWidth == BigUInt(words: [0, 1]))
    }

    @Test func floatingPointConversions() {
        #expect(BigUInt(exactly: 0x1p70 as Double) == BigUInt(1) << 70)
        #expect(BigUInt(exactly: 3.5) == nil)
        #expect(BigUInt(3.9) == 3)
        #expect(BigUInt(-3.9) == 0)
        #expect(BigUInt(Double.nan) == 0)
        #expect(BigUInt(Double.infinity) == 0)
        #expect(BigUInt(1e30) == BigUInt("1000000000000000019884624838656"))
    }
}

@Suite struct BigUIntLawTests {
    @Test func ringLaws() {
        var generator = SplitMix64(seed: 11)
        for _ in 0..<300 {
            let a = BigUInt.edgy(maxLimbs: 12, using: &generator)
            let b = BigUInt.edgy(maxLimbs: 12, using: &generator)
            let c = BigUInt.edgy(maxLimbs: 12, using: &generator)
            #expect((a + b) + c == a + (b + c))
            #expect(a + b == b + a)
            #expect((a * b) * c == a * (b * c))
            #expect(a * b == b * a)
            #expect(a * (b + c) == a * b + a * c)
            #expect(a + 0 == a)
            #expect(a * 1 == a)
            #expect(a * 0 == 0)
            #expect((a + b) - b == a)
        }
    }

    @Test func divisionReconstructsTheDividend() {
        var generator = SplitMix64(seed: 12)
        for _ in 0..<2_000 {
            let dividend = BigUInt.edgy(maxLimbs: 10, using: &generator)
            let divisor = BigUInt.edgy(maxLimbs: 6, using: &generator)
            let (quotient, remainder) = dividend.quotientAndRemainder(dividingBy: divisor)
            #expect(quotient * divisor + remainder == dividend)
            #expect(divisor.isZero || remainder < divisor)
        }
    }

    @Test func divisionByZeroIsTotal() {
        let value = BigUInt(42)
        #expect(value / 0 == 0)
        #expect(value % 0 == value)
        #expect(value.divided(by: 0) == .failure(.divisionByZero))
    }

    @Test func knuthAddBackStep() {
        // Hacker's Delight's add-back case for 32-bit digits, scaled to 64: the first quotient
        // estimate is one too large and only the final subtraction notices.
        let top = UInt(1) << (UInt.bitWidth - 1)
        let dividend = BigUInt(words: [0, top - 1, top])
        let divisor = BigUInt(words: [1, top])
        let (quotient, remainder) = dividend.quotientAndRemainder(dividingBy: divisor)
        #expect(quotient * divisor + remainder == dividend)
        #expect(remainder < divisor)
    }

    @Test func knownQuotient() {
        let divisor = BigUInt(1) << 192 + 12_345
        let dividend = (BigUInt(1) << 256 - 1) * divisor + 98_765
        #expect(dividend / divisor == BigUInt("115792089237316195423570985008687907853269984665640564039457584007913129639935"))
        #expect(dividend % divisor == 98_765)
    }

    @Test func karatsubaAgreesWithSchoolbook() {
        var generator = SplitMix64(seed: 13)
        for _ in 0..<40 {
            let lhs = BigUInt.edgy(maxLimbs: 150, using: &generator).limbs
            let rhs = BigUInt.edgy(maxLimbs: 150, using: &generator).limbs
            guard !lhs.isEmpty, !rhs.isEmpty else { continue }
            #expect(Limbs.karatsuba(lhs, rhs) == Limbs.schoolbook(lhs, rhs))
        }
    }

    @Test func truncatedSubtraction() {
        #expect(BigUInt(3) - 5 == 0)
        #expect(BigUInt(3).subtractingChecked(5) == .failure(.negativeDifference))
        #expect(BigUInt(5).subtractingChecked(3) == .success(2))
    }

    @Test func shiftsAndBits() {
        let value = BigUInt(1) << 200
        #expect(value.significantBitCount == 201)
        #expect(value.bit(at: 200))
        #expect(!value.bit(at: 199))
        #expect(value.trailingZeroBitCount == 200)
        #expect(value >> 200 == 1)
        #expect(value >> 201 == 0)
        #expect(value << -200 == 1)
        #expect(BigUInt(0).significantBitCount == 0)
    }

    @Test func gcdThroughTheIntegerProtocol() {
        let a = BigUInt(2).power(100) * 3 * 7
        let b = BigUInt(2).power(64) * 7 * 11
        #expect(a.gcd(b) == BigUInt(2).power(64) * 7)
    }
}

@Suite struct BigUIntConversionTests {
    @Test func decimalKnownValue() {
        #expect(BigUInt(2).power(100).description == "1267650600228229401496703205376")
        #expect(BigUInt("1267650600228229401496703205376") == BigUInt(2).power(100))
        #expect(BigUInt(0).description == "0")
    }

    @Test func radixRoundTrips() {
        var generator = SplitMix64(seed: 14)
        for radix in 2...36 {
            for _ in 0..<10 {
                let value = BigUInt.edgy(maxLimbs: 8, using: &generator)
                let text = value.string(radix: radix, uppercase: radix.isMultiple(of: 2))
                #expect(BigUInt(text, radix: radix) == value)
                #expect(text == String(value, radix: radix, uppercase: radix.isMultiple(of: 2)))
            }
        }
    }

    @Test func rejectsMalformedText() {
        #expect(BigUInt("") == nil)
        #expect(BigUInt("+") == nil)
        #expect(BigUInt("12a") == nil)
        #expect(BigUInt("-1") == nil)
        #expect(BigUInt(" 1") == nil)
        #expect(BigUInt("19", radix: 9) == nil)
        #expect(BigUInt("1", radix: 37) == nil)
        #expect(BigUInt("+42") == 42)
    }

    @Test func hex() {
        #expect(BigUInt(hex: "0xFFFF") == 65_535)
        #expect(BigUInt(hex: "ffff") == 65_535)
        #expect(BigUInt(hex: "0x") == nil)
        #expect(BigUInt(65_535).hex == "ffff")
    }

    @Test func bytes() {
        let value = BigUInt(hex: "0102030405060708090a") ?? 0
        #expect(value.bigEndianBytes == [1, 2, 3, 4, 5, 6, 7, 8, 9, 10])
        #expect(value.littleEndianBytes == [10, 9, 8, 7, 6, 5, 4, 3, 2, 1])
        #expect(BigUInt(bigEndian: value.bigEndianBytes) == value)
        #expect(BigUInt(littleEndian: value.littleEndianBytes) == value)
        #expect(BigUInt(bigEndian: [0, 0, 0, 1]) == 1)
        #expect(BigUInt(0).bigEndianBytes.isEmpty)
        #expect(value.byteCount == 10)
    }

    @Test func paddedBytes() {
        #expect(BigUInt(5).bigEndianBytes(width: 4) == .success([0, 0, 0, 5]))
        #expect(BigUInt(5).littleEndianBytes(width: 4) == .success([5, 0, 0, 0]))
        #expect(BigUInt(0).bigEndianBytes(width: 2) == .success([0, 0]))
        #expect(BigUInt(0x1_0000).bigEndianBytes(width: 2) == .failure(.doesNotFit(required: 3, available: 2)))
    }

    @Test func bytesRoundTrip() {
        var generator = SplitMix64(seed: 15)
        for _ in 0..<200 {
            let value = BigUInt.edgy(maxLimbs: 8, using: &generator)
            #expect(BigUInt(bigEndian: value.bigEndianBytes) == value)
            #expect(value.bigEndianBytes(width: 70).map { BigUInt(bigEndian: $0) } == .success(value))
        }
    }

    @Test func codableAsDecimalString() throws {
        let value = BigUInt(2).power(100)
        let data = try JSONEncoder().encode([value])
        #expect(String(bytes: data, encoding: .utf8) == "[\"1267650600228229401496703205376\"]")
        #expect(try JSONDecoder().decode([BigUInt].self, from: data) == [value])
        #expect(throws: DecodingError.self) { try JSONDecoder().decode([BigUInt].self, from: Data("[\"x\"]".utf8)) }
    }

    @Test func randomStaysInRange() {
        var generator = SplitMix64(seed: 16)
        let bound = BigUInt(10).power(40)
        for _ in 0..<200 {
            #expect(BigUInt.random(below: bound, using: &generator) < bound)
            #expect(BigUInt.random(bitCount: 100, using: &generator).significantBitCount <= 100)
            #expect((5...9).contains(BigUInt.random(in: 5...9, using: &generator)))
        }
        #expect(BigUInt.random(below: 0, using: &generator) == 0)
    }
}
