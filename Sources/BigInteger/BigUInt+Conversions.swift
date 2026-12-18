// SPDX-License-Identifier: Apache-2.0

// MARK: - Text

extension BigUInt: CustomStringConvertible, LosslessStringConvertible {
    /// Decimal digits.
    public var description: String { string(radix: 10) }

    /// Parses decimal digits, with an optional leading `+`.
    public init?(_ description: String) {
        self.init(description, radix: 10)
    }

    /// Parses digits in `radix` (2…36), with an optional leading `+`. Letters are
    /// case-insensitive; no separators, spaces or prefixes. `nil` for anything else.
    ///
    /// ```swift
    /// BigUInt("ff", radix: 16)   // 255
    /// ```
    public init?<Text: StringProtocol>(_ text: Text, radix: Int) {
        guard (2...36).contains(radix) else { return nil }
        let digits = text.utf8.first == UInt8(ascii: "+") ? text.utf8.dropFirst() : text.utf8[...]
        guard !digits.isEmpty else { return nil }
        let chunkBase = Self.chunk(radix: radix).base
        var limbs: [Limb] = []
        var (chunk, chunkScale): (Limb, Limb) = (0, 1)
        for byte in digits {
            guard let digit = Self.digitValue(byte), digit < radix else { return nil }
            chunk = chunk * Limb(radix) + Limb(digit)
            chunkScale *= Limb(radix)
            if chunkScale == chunkBase {
                Limbs.multiplyAdd(&limbs, multiplier: chunkBase, addend: chunk)
                (chunk, chunkScale) = (0, 1)
            }
        }
        if chunkScale > 1 {
            Limbs.multiplyAdd(&limbs, multiplier: chunkScale, addend: chunk)
        }
        self.init(limbs: limbs)
    }

    /// Parses hexadecimal digits, with or without a `0x` prefix.
    ///
    /// ```swift
    /// BigUInt(hex: "0xFFFF")   // 65535
    /// ```
    public init?(hex: String) {
        let digits = hex.hasPrefix("0x") || hex.hasPrefix("0X") ? hex.dropFirst(2) : hex[...]
        self.init(digits, radix: 16)
    }

    /// Lowercase hexadecimal digits, no prefix: `"0"` for zero.
    public var hex: String { string(radix: 16) }

    /// The value written in `radix` (2…36; anything else is clamped into that range).
    ///
    /// Peels off one word-sized chunk of digits per division, so it's quadratic in the length
    /// but with a small constant: a 3072-bit value takes 49 single-word divisions in base 10.
    public func string(radix: Int = 10, uppercase: Bool = false) -> String {
        let radix = Swift.min(Swift.max(radix, 2), 36)
        guard !isZero else { return "0" }
        let (chunkBase, chunkLength) = Self.chunk(radix: radix)
        var (rest, chunks): ([Limb], [Limb]) = (limbs, [])
        while !rest.isEmpty {
            let (quotient, remainder) = Limbs.divide(rest, by: chunkBase)
            chunks.append(remainder)
            rest = quotient
        }
        let leading = String(chunks.removeLast(), radix: radix, uppercase: uppercase)
        return chunks.reversed().reduce(into: leading) { text, chunk in
            let digits = String(chunk, radix: radix, uppercase: uppercase)
            text += String(repeating: "0", count: chunkLength - digits.count) + digits
        }
    }

    /// The largest power of `radix` that fits a limb, and its exponent.
    static func chunk(radix: Int) -> (base: Limb, length: Int) {
        var (base, length): (Limb, Int) = (Limb(radix), 1)
        while case let (next, overflow) = base.multipliedReportingOverflow(by: Limb(radix)), !overflow {
            (base, length) = (next, length + 1)
        }
        return (base, length)
    }

    private static func digitValue(_ byte: UInt8) -> Int? {
        switch byte {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): Int(byte - UInt8(ascii: "0"))
        case UInt8(ascii: "a")...UInt8(ascii: "z"): Int(byte - UInt8(ascii: "a")) + 10
        case UInt8(ascii: "A")...UInt8(ascii: "Z"): Int(byte - UInt8(ascii: "A")) + 10
        default: nil
        }
    }
}

// MARK: - Bytes

public extension BigUInt {
    /// The value of `bytes` read most significant first. Any length; leading zero bytes are fine.
    ///
    /// ```swift
    /// BigUInt(bigEndian: [0x01, 0x00])   // 256
    /// ```
    init<Bytes: Sequence>(bigEndian bytes: Bytes) where Bytes.Element == UInt8 {
        self.init(littleEndian: bytes.reversed())
    }

    /// The value of `bytes` read least significant first.
    init<Bytes: Sequence>(littleEndian bytes: Bytes) where Bytes.Element == UInt8 {
        let bytesPerLimb = Limb.bitWidth / 8
        let all = Array(bytes)
        let limbs = stride(from: 0, to: all.count, by: bytesPerLimb).map { start in
            all[start..<Swift.min(start + bytesPerLimb, all.count)].enumerated().reduce(Limb(0)) { limb, byte in
                limb | Limb(byte.element) << (8 * byte.offset)
            }
        }
        self.init(limbs: limbs)
    }

    /// How many bytes the value needs: `0` for zero.
    var byteCount: Int { (significantBitCount + 7) / 8 }

    /// The shortest little-endian bytes: `[]` for zero.
    var littleEndianBytes: [UInt8] {
        Array(limbs.flatMap { limb in (0..<Limb.bitWidth / 8).map { UInt8(truncatingIfNeeded: limb >> (8 * $0)) } }.prefix(byteCount))
    }

    /// The shortest big-endian bytes, most significant first: `[]` for zero.
    var bigEndianBytes: [UInt8] { littleEndianBytes.reversed() }

    /// Exactly `width` big-endian bytes, zero-padded on the left — SRP's `PAD()`. Fails with
    /// ``BigIntegerError/doesNotFit(required:available:)`` when the value needs more.
    ///
    /// ```swift
    /// BigUInt(5).bigEndianBytes(width: 4)   // .success([0, 0, 0, 5])
    /// ```
    func bigEndianBytes(width: Int) -> Result<[UInt8], BigIntegerError> {
        littleEndianBytes(width: width).map { $0.reversed() }
    }

    /// Exactly `width` little-endian bytes, zero-padded at the end.
    func littleEndianBytes(width: Int) -> Result<[UInt8], BigIntegerError> {
        byteCount > width
            ? .failure(.doesNotFit(required: byteCount, available: width))
            : .success(littleEndianBytes + [UInt8](repeating: 0, count: width - byteCount))
    }
}

// MARK: - Codable

extension BigUInt: Codable {
    /// Decodes a decimal string, which keeps every digit in formats such as JSON whose
    /// numbers are doubles.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = BigUInt(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a decimal unsigned integer: \(text)")
        }
        self = value
    }

    /// Encodes as a decimal string.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}

// MARK: - Random

public extension BigUInt {
    /// A uniformly random value with at most `bitCount` bits: in `0 ..< 2^bitCount`.
    /// The generator is a parameter, so a seeded one gives the same value every time.
    static func random<G: RandomNumberGenerator>(bitCount: Int, using generator: inout G) -> BigUInt {
        let (fullLimbs, extraBits) = Swift.max(bitCount, 0).quotientAndRemainder(dividingBy: Limb.bitWidth)
        var limbs: [Limb] = []
        limbs.reserveCapacity(fullLimbs + 1)
        for _ in 0..<fullLimbs {
            limbs.append(generator.next())
        }
        if extraBits > 0 {
            limbs.append(generator.next() >> (Limb.bitWidth - extraBits))
        }
        return BigUInt(limbs: limbs)
    }

    /// A uniformly random value in `0 ..< bound`, by rejection sampling; `0` when `bound` is zero.
    static func random<G: RandomNumberGenerator>(below bound: BigUInt, using generator: inout G) -> BigUInt {
        guard !bound.isZero else { return .zero }
        var candidate = random(bitCount: bound.significantBitCount, using: &generator)
        while candidate >= bound {
            candidate = random(bitCount: bound.significantBitCount, using: &generator)
        }
        return candidate
    }

    /// A uniformly random value in `range`.
    static func random<G: RandomNumberGenerator>(in range: ClosedRange<BigUInt>, using generator: inout G) -> BigUInt {
        range.lowerBound + random(below: range.upperBound - range.lowerBound + 1, using: &generator)
    }

    /// A uniformly random value in `range`; `range.lowerBound` when the range is empty, where
    /// `Int.random(in:)` would trap.
    static func random<G: RandomNumberGenerator>(in range: Range<BigUInt>, using generator: inout G) -> BigUInt {
        range.lowerBound + random(below: range.upperBound - range.lowerBound, using: &generator)
    }
}

public extension BigInt {
    /// A uniformly random value in `range`. The generator is a parameter, so a seeded one gives the
    /// same value every time.
    static func random<G: RandomNumberGenerator>(in range: ClosedRange<BigInt>, using generator: inout G) -> BigInt {
        range.lowerBound + BigInt(BigUInt.random(below: (range.upperBound - range.lowerBound).magnitude + 1, using: &generator))
    }

    /// A uniformly random value in `range`; `range.lowerBound` when the range is empty, where
    /// `Int.random(in:)` would trap.
    static func random<G: RandomNumberGenerator>(in range: Range<BigInt>, using generator: inout G) -> BigInt {
        range.lowerBound + BigInt(BigUInt.random(below: (range.upperBound - range.lowerBound).magnitude, using: &generator))
    }
}
