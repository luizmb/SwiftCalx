// SPDX-License-Identifier: Apache-2.0

import IntegerNumber

extension BigUInt: UnsignedInteger, ℤ {
    public typealias Words = [UInt]
    public typealias Stride = BigInt

    public static var isSigned: Bool { false }

    /// The value as `UInt` words, least significant first; `[0]` for zero.
    public var words: [UInt] { limbs.isEmpty ? [0] : limbs }

    /// Whole words, as `BinaryInteger` defines it: `words.count * UInt.bitWidth`.
    /// For the bits the value actually needs, see ``significantBitCount``.
    public var bitWidth: Int { words.count * UInt.bitWidth }

    public var trailingZeroBitCount: Int {
        guard let index = limbs.firstIndex(where: { $0 != 0 }) else { return UInt.bitWidth }
        return index * UInt.bitWidth + limbs[index].trailingZeroBitCount
    }

    /// Negative values become `0`. Use `init(exactly:)` to tell them apart.
    public init<T: BinaryInteger>(_ source: T) {
        self.init(clamping: source)
    }

    public init<T: BinaryInteger>(clamping source: T) {
        self = source < 0 ? .zero : BigUInt(limbs: Array(source.words))
    }

    /// The bits of `source`'s words as written: a negative `Int` gives its 64-bit two's
    /// complement, since an unbounded unsigned type has no finite width to wrap to.
    public init<T: BinaryInteger>(truncatingIfNeeded source: T) {
        self.init(limbs: Array(source.words))
    }

    /// The integer part of `source`, truncated toward zero. NaN, infinities and negative
    /// values become `0`.
    public init<T: BinaryFloatingPoint>(_ source: T) {
        self = BigUInt(exactly: source.rounded(.towardZero)) ?? .zero
    }

    public init?<T: BinaryFloatingPoint>(exactly source: T) {
        guard source.isFinite, source >= 0, source.rounded(.towardZero) == source else { return nil }
        guard !source.isZero else {
            self = .zero
            return
        }
        // source = 1.significand × 2^exponent, with significandBitCount fraction bits.
        let significand = BigUInt(source.significandBitPattern) | BigUInt(1) << T.significandBitCount
        let shift = Int(source.exponent) - T.significandBitCount
        // A negative shift moves right; one of the two shifts is always by 0.
        self = (significand << Swift.max(shift, 0)) >> Swift.max(-shift, 0)
    }

    // MARK: Bitwise

    public static prefix func ~ (value: BigUInt) -> BigUInt {
        BigUInt(limbs: value.words.map { ~$0 })
    }

    public static func & (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        BigUInt(limbs: zip(lhs.limbs, rhs.limbs).map { $0 & $1 })
    }

    public static func &= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs & rhs
    }

    public static func | (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        BigUInt(normalizedLimbs: padded(lhs.limbs, rhs.limbs).map { $0 | $1 })
    }

    public static func |= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs | rhs
    }

    public static func ^ (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        BigUInt(limbs: padded(lhs.limbs, rhs.limbs).map { $0 ^ $1 })
    }

    public static func ^= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs ^ rhs
    }

    private static func padded(_ lhs: [Limb], _ rhs: [Limb]) -> Zip2Sequence<[Limb], [Limb]> {
        let count = Swift.max(lhs.count, rhs.count)
        return zip(
            lhs + [Limb](repeating: 0, count: count - lhs.count),
            rhs + [Limb](repeating: 0, count: count - rhs.count)
        )
    }

    // MARK: Shifts

    /// A negative shift goes the other way, as for the standard integer types. A shift count
    /// beyond `Int` gives `0` (shifting left that far wouldn't fit in memory anyway).
    public static func << <RHS: BinaryInteger>(lhs: BigUInt, rhs: RHS) -> BigUInt {
        guard let bits = Int(exactly: rhs) else { return .zero }
        return bits >= 0
            ? BigUInt(normalizedLimbs: Limbs.shiftedLeft(lhs.limbs, bits: bits))
            : BigUInt(normalizedLimbs: Limbs.shiftedRight(lhs.limbs, bits: bits == .min ? .max : -bits))
    }

    public static func <<= <RHS: BinaryInteger>(lhs: inout BigUInt, rhs: RHS) {
        lhs = lhs << rhs
    }

    public static func >> <RHS: BinaryInteger>(lhs: BigUInt, rhs: RHS) -> BigUInt {
        guard let bits = Int(exactly: rhs) else { return .zero }
        return bits >= 0
            ? BigUInt(normalizedLimbs: Limbs.shiftedRight(lhs.limbs, bits: bits))
            : BigUInt(normalizedLimbs: Limbs.shiftedLeft(lhs.limbs, bits: bits == .min ? .max : -bits))
    }

    public static func >>= <RHS: BinaryInteger>(lhs: inout BigUInt, rhs: RHS) {
        lhs = lhs >> rhs
    }

    // MARK: Strideable

    public func distance(to other: BigUInt) -> BigInt {
        BigInt(other) - BigInt(self)
    }

    /// Stops at zero rather than going negative.
    public func advanced(by distance: BigInt) -> BigUInt {
        distance.isNegative ? self - distance.magnitude : self + distance.magnitude
    }
}
