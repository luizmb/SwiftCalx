// SPDX-License-Identifier: Apache-2.0

import CoreFP
import DataStructure

// Big integers as FP codecs: one value describes both reading a number out of a larger input and
// writing it back, so a format that carries big integers (a protocol message, a TLV item, a
// config line) is built by composing these with FP's own primitives instead of hand-written
// slicing on one side and string concatenation on the other.

/// What a digit run or byte run that isn't a number fails with. It never escapes: codecs report it
/// as a `ParseError` expecting their label.
struct NotANumber: Error {}

public extension BigUInt {
    /// Digits in `radix` (2…36) as a codec: parsing reads the longest run of digits, either case,
    /// and fails if there are none; printing writes ``string(radix:uppercase:)``. No sign, prefix
    /// or separators: compose those around it.
    ///
    /// ```swift
    /// let pair = BigUInt.textCodec().zip(StringCodec<Void, ParseError<String.Index>>.literal(",").seqRight(BigUInt.textCodec()))
    /// pair.parseAll("12,34")          // .success((12, 34))
    /// pair.print((12, 34))            // .success("12,34")
    /// ```
    static func textCodec(radix: Int = 10, uppercase: Bool = false) -> StringCodec<BigUInt, ParseError<String.Index>> {
        StringCodec<Substring, ParseError<String.Index>>
            .prefix(while: isDigit(radix: radix))
            .map(
                PartialIso<Substring, BigUInt, NotANumber>(
                    apply: { BigUInt($0, radix: radix).map(Result.success) ?? .failure(NotANumber()) },
                    unapply: { .success(Substring($0.string(radix: radix, uppercase: uppercase))) }
                ),
                expecting: "base-\(radix) digits"
            )
    }

    /// Exactly `byteCount` bytes, most significant first, as a codec: the fixed-width fields of
    /// binary formats (SRP's padded values, a 32-byte key). Printing pads with leading zeros and
    /// fails on a value that needs more than `byteCount` bytes.
    static func bigEndianCodec(byteCount: Int) -> ByteCodec<BigUInt, ParseError<Int>> {
        fixedWidth(byteCount, "\(byteCount)-byte big-endian integer", BigUInt.init(bigEndian:)) {
            $0.bigEndianBytes(width: byteCount)
        }
    }

    /// Exactly `byteCount` bytes, least significant first; see ``bigEndianCodec(byteCount:)``.
    static func littleEndianCodec(byteCount: Int) -> ByteCodec<BigUInt, ParseError<Int>> {
        fixedWidth(byteCount, "\(byteCount)-byte little-endian integer", BigUInt.init(littleEndian:)) {
            $0.littleEndianBytes(width: byteCount)
        }
    }

    /// Every remaining byte, most significant first; prints the minimal ``bigEndianBytes``.
    /// Bound it with FP's `isolate(_:)` or `lengthPrefixed(by:)` to read one field of a larger
    /// input: a TLV value is `BigUInt.bigEndianCodec.lengthPrefixed(by: length)`.
    static var bigEndianCodec: ByteCodec<BigUInt, ParseError<Int>> {
        ByteCodec<ArraySlice<UInt8>, ParseError<Int>>.rest.map(
            PartialIso<ArraySlice<UInt8>, BigUInt, ParseError<Int>>(
                apply: { .success(BigUInt(bigEndian: $0)) },
                unapply: { .success(ArraySlice($0.bigEndianBytes)) }
            )
        )
    }

    private static func fixedWidth(
        _ byteCount: Int,
        _ label: String,
        _ read: @escaping @Sendable (ArraySlice<UInt8>) -> BigUInt,
        _ write: @escaping @Sendable (BigUInt) -> Result<[UInt8], BigIntegerError>
    ) -> ByteCodec<BigUInt, ParseError<Int>> {
        ByteCodec<ArraySlice<UInt8>, ParseError<Int>>
            .prefix(byteCount)
            .map(PartialIso(apply: { .success(read($0)) }, unapply: { write($0).map(ArraySlice.init) }), expecting: label)
    }

    /// Whether a character is one of `radix`'s digits, in either case.
    static func isDigit(radix: Int) -> @Sendable (Character) -> Bool {
        { character in character.asciiValue.flatMap(digitValue).map { $0 < radix } ?? false }
    }
}

public extension BigInt {
    /// Digits in `radix` (2…36) with an optional leading `-`, as a codec: parsing reads `-` (if
    /// present) then ``BigUInt/textCodec(radix:uppercase:)``; printing writes
    /// ``string(radix:uppercase:)``. `-0` reads as zero, so it prints back as `0`.
    ///
    /// ```swift
    /// BigInt.textCodec().parseAll("-42")    // .success(-42)
    /// BigInt.textCodec(radix: 16).print(-255)   // .success("-ff")
    /// ```
    static func textCodec(radix: Int = 10, uppercase: Bool = false) -> StringCodec<BigInt, ParseError<String.Index>> {
        StringCodec<Bool, ParseError<String.Index>>
            .oneOf(StringCodec<Void, ParseError<String.Index>>.literal("-").seqRight(.exactly(true)), .exactly(false))
            .zip(BigUInt.textCodec(radix: radix, uppercase: uppercase))
            .map(
                PartialIso<(Bool, BigUInt), BigInt, ParseError<String.Index>>(
                    apply: { .success(BigInt(isNegative: $0.0, magnitude: $0.1)) },
                    unapply: { .success(($0.isNegative, $0.magnitude)) }
                )
            )
    }
}
