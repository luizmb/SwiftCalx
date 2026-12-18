// SPDX-License-Identifier: Apache-2.0

import IntegerNumber

extension BigInt: SignedInteger, ℤ {
    public typealias Words = [UInt]
    public typealias Stride = BigInt
    public typealias Magnitude = BigUInt

    public static var isSigned: Bool { true }

    /// The shortest two's complement words that hold the value and its sign bit,
    /// least significant first: `[0]` for zero, `[UInt.max]` for `-1`.
    public var words: [UInt] {
        var words = twosComplement(count: magnitude.limbs.count + 1)
        while words.count > 1, words[words.count - 1] == (isNegative ? .max : 0),
              (words[words.count - 2] >> (UInt.bitWidth - 1) == 1) == isNegative {
            words.removeLast()
        }
        return words
    }

    /// `words.count * UInt.bitWidth`.
    public var bitWidth: Int { words.count * UInt.bitWidth }

    public var trailingZeroBitCount: Int {
        isZero ? UInt.bitWidth : magnitude.trailingZeroBitCount
    }

    public init<T: BinaryInteger>(_ source: T) {
        self = source < 0
            ? BigInt(isNegative: true, magnitude: BigUInt(source.magnitude))
            : BigInt(BigUInt(source))
    }

    public init<T: BinaryInteger>(truncatingIfNeeded source: T) {
        self.init(source)
    }

    public init<T: BinaryInteger>(clamping source: T) {
        self.init(source)
    }

    /// The integer part of `source`, truncated toward zero. NaN and infinities become `0`.
    public init<T: BinaryFloatingPoint>(_ source: T) {
        self.init(isNegative: source < 0, magnitude: BigUInt(source.magnitude))
    }

    public init?<T: BinaryFloatingPoint>(exactly source: T) {
        guard let magnitude = BigUInt(exactly: source.magnitude) else { return nil }
        self.init(isNegative: source < 0, magnitude: magnitude)
    }

    // MARK: Two's complement

    /// The value as `count` two's complement limbs (`count` must leave room for the sign bit).
    func twosComplement(count: Int) -> [Limb] {
        let padded = magnitude.limbs + [Limb](repeating: 0, count: count - magnitude.limbs.count)
        guard isNegative else { return padded }
        var carry: Limb = 1
        return padded.map { limb in
            let (sum, overflow) = (~limb).addingReportingOverflow(carry)
            carry = overflow ? 1 : 0
            return sum
        }
    }

    init(twosComplement limbs: [Limb]) {
        guard let top = limbs.last, top >> (Limb.bitWidth - 1) == 1 else {
            self.init(BigUInt(limbs: limbs))
            return
        }
        let positive = BigInt(isNegative: false, magnitude: BigUInt(limbs: limbs.map { ~$0 }))
        self = -(positive + 1)
    }

    private static func bitwise(_ lhs: BigInt, _ rhs: BigInt, _ operation: (Limb, Limb) -> Limb) -> BigInt {
        let count = Swift.max(lhs.magnitude.limbs.count, rhs.magnitude.limbs.count) + 1
        return BigInt(twosComplement: zip(lhs.twosComplement(count: count), rhs.twosComplement(count: count)).map(operation))
    }

    // MARK: Bitwise

    /// `-x - 1`, as for an infinitely sign-extended two's complement number.
    public static prefix func ~ (value: BigInt) -> BigInt {
        -value - 1
    }

    public static func & (lhs: BigInt, rhs: BigInt) -> BigInt {
        bitwise(lhs, rhs, &)
    }

    public static func &= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs & rhs
    }

    public static func | (lhs: BigInt, rhs: BigInt) -> BigInt {
        bitwise(lhs, rhs, |)
    }

    public static func |= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs | rhs
    }

    public static func ^ (lhs: BigInt, rhs: BigInt) -> BigInt {
        bitwise(lhs, rhs, ^)
    }

    public static func ^= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs ^ rhs
    }

    // MARK: Shifts

    /// Multiplies by `2^rhs`; a negative count shifts right.
    public static func << <RHS: BinaryInteger>(lhs: BigInt, rhs: RHS) -> BigInt {
        if rhs < 0 {
            lhs >> (0 - BigInt(rhs))
        } else {
            BigInt(isNegative: lhs.isNegative, magnitude: lhs.magnitude << rhs)
        }
    }

    public static func <<= <RHS: BinaryInteger>(lhs: inout BigInt, rhs: RHS) {
        lhs = lhs << rhs
    }

    /// Arithmetic shift: divides by `2^rhs` rounding toward negative infinity, so
    /// `-1 >> 5 == -1`. A negative count shifts left.
    public static func >> <RHS: BinaryInteger>(lhs: BigInt, rhs: RHS) -> BigInt {
        guard rhs >= 0 else { return lhs << (0 - BigInt(rhs)) }
        guard lhs.isNegative else { return BigInt(lhs.magnitude >> rhs) }
        return -BigInt((lhs.magnitude - 1) >> rhs) - 1
    }

    public static func >>= <RHS: BinaryInteger>(lhs: inout BigInt, rhs: RHS) {
        lhs = lhs >> rhs
    }

    // MARK: Strideable

    public func distance(to other: BigInt) -> BigInt {
        other - self
    }

    public func advanced(by distance: BigInt) -> BigInt {
        self + distance
    }
}
