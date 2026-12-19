// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import DataStructure
import Testing

@Suite struct BigIntegerCodecTests {
    typealias Text<A: Sendable> = StringCodec<A, ParseError<String.Index>>
    typealias Bytes<A: Sendable> = ByteCodec<A, ParseError<Int>>

    let large = BigUInt(3).power(80)

    @Test func textReadsTheLongestDigitRunAndLeavesTheRest() {
        let (result, rest) = BigUInt.textCodec().parse("0042,7")
        #expect(result == .success(42))
        #expect(rest == ",7")
        #expect(BigUInt.textCodec(radix: 16).parseAll("FfFf") == .success(65_535))
        #expect(BigUInt.textCodec().parseAll(Substring(large.description)) == .success(large))
    }

    @Test func textWithoutDigitsFailsWhereTheDigitsShouldBe() {
        let input: Substring = "x1"
        #expect(BigUInt.textCodec().parse(input).result == .failure(ParseError(at: input.startIndex, expected: ["base-10 digits"])))
        #expect(BigUInt.textCodec(radix: 2).parseAll("12").isFailure)
    }

    @Test func textPrintsInTheRadixAndCase() {
        #expect(BigUInt.textCodec(radix: 16, uppercase: true).print(255) == .success("FF"))
        #expect(BigInt.textCodec(radix: 16).print(-255) == .success("-ff"))
        #expect(BigInt.textCodec().print(0) == .success("0"))
    }

    @Test func signedTextReadsAnOptionalMinus() {
        #expect(BigInt.textCodec().parseAll("-42") == .success(-42))
        #expect(BigInt.textCodec().parseAll("42") == .success(42))
        #expect(BigInt.textCodec().parseAll("-0") == .success(0))
        #expect(BigInt.textCodec().parseAll("+1").isFailure)
        #expect(BigInt.textCodec().parseAll("-").isFailure)
    }

    @Test func textComposesIntoLargerFormats() {
        let pair = BigInt.textCodec().zip(Text<Void>.literal(",").seqRight(BigUInt.textCodec()))
        let parsed = pair.parseAll("-12,34")
        #expect(parsed.map(\.0) == .success(-12))
        #expect(parsed.map(\.1) == .success(34))
        #expect(pair.print((-12, 34)) == .success("-12,34"))
        #expect(BigUInt.textCodec().sepBy(Text<Void>.literal(",")).parseAll("1,22,333") == .success([1, 22, 333]))
    }

    @Test func fixedWidthBytesPadAndRefuseWhatDoesNotFit() {
        #expect(BigUInt.bigEndianCodec(byteCount: 4).print(0x0102) == .success([0, 0, 1, 2]))
        #expect(BigUInt.littleEndianCodec(byteCount: 4).print(0x0102) == .success([2, 1, 0, 0]))
        #expect(BigUInt.bigEndianCodec(byteCount: 1).print(0x0102).isFailure)
        let (result, rest) = BigUInt.bigEndianCodec(byteCount: 2).parse([1, 2, 3])
        #expect(result == .success(0x0102))
        #expect(rest == [3])
        #expect(BigUInt.bigEndianCodec(byteCount: 4).parse([1, 2]).result.isFailure)
    }

    @Test func minimalBytesTakeTheRestAndBoundWithALengthPrefix() {
        let length = Bytes<UInt8>.token.map(
            PartialIso<UInt8, Int, ParseError<Int>>(
                apply: { .success(Int($0)) },
                unapply: { UInt8(exactly: $0).map(Result.success) ?? .failure(ParseError(expected: ["a length below 256"])) }
            )
        )
        let tlv = BigUInt.bigEndianCodec.lengthPrefixed(by: length)
        #expect(tlv.print(0x0102_03) == .success([3, 1, 2, 3]))
        let (result, rest) = tlv.parse([2, 0xAB, 0xCD, 0xFF])
        #expect(result == .success(0xABCD))
        #expect(rest == [0xFF])
    }

    @Test func codecsRoundTripForAllDrawnValues() {
        let naturals = Gen<SplitMix64, BigUInt>.bigUInt(bitCount: 300)
        let bound = BigInt(BigUInt(1) << 300)
        let integers = Gen<SplitMix64, BigInt>.bigInt(in: -bound...bound)
        for radix in [2, 10, 16, 36] {
            #expect(BigUInt.textCodec(radix: radix).printParseViolation(forAll: naturals, using: SplitMix64(seed: UInt64(radix))) == nil)
            #expect(BigInt.textCodec(radix: radix).printParseViolation(forAll: integers, using: SplitMix64(seed: UInt64(radix))) == nil)
        }
        #expect(BigUInt.bigEndianCodec(byteCount: 38).printParseViolation(forAll: naturals, using: SplitMix64(seed: 1)) == nil)
        #expect(BigUInt.littleEndianCodec(byteCount: 38).printParseViolation(forAll: naturals, using: SplitMix64(seed: 2)) == nil)
        #expect(BigUInt.bigEndianCodec.printParseViolation(forAll: naturals, using: SplitMix64(seed: 3)) == nil)
    }
}

private extension Result {
    var isFailure: Bool {
        switch self {
        case .success: false
        case .failure: true
        }
    }
}
