// SPDX-License-Identifier: Apache-2.0

import IntegerNumber

/// An arbitrary-precision unsigned integer.
///
/// Stored as `UInt` limbs, least significant first, with no leading zero limbs (zero has no
/// limbs at all), so equal values always have equal storage and `==` / `hash` are structural.
/// A value type with copy-on-write storage, `Sendable`, and pure: every operation returns a
/// new value.
///
/// `BigUInt` is a full `UnsignedInteger`, so generic `BinaryInteger` code works with it, and
/// it conforms to `ℤ`. Two operations that trap on `UInt` are made total
/// instead, following the convention of proof assistants such as Lean:
///
/// - `a - b` with `b > a` is `0` (truncated subtraction). ``subtractingChecked(_:)`` returns
///   a `Result` when that case matters.
/// - `a / 0` is `0` and `a % 0` is `a`, which keeps `(a / b) * b + a % b == a` true for
///   every `b`. `divided(by:)` returns a `Result` instead.
///
/// Multiplication is schoolbook below 96 limbs (6144 bits) and Karatsuba above; division is Knuth's
/// Algorithm D. Nothing here runs in constant time: don't use it where timing can leak a secret.
///
/// ```swift
/// let n = BigUInt(1) << 255 - 19
/// n.significantBitCount      // 255
/// String(n, radix: 16)       // "7fff…ffed"
/// ```
public struct BigUInt: Sendable, Hashable {
    let limbs: [Limb]

    init(limbs: [Limb]) {
        self.limbs = Limbs.normalized(limbs)
    }

    /// Wraps limbs that are already normalised: skips the trailing-zero scan.
    init(normalizedLimbs: [Limb]) {
        limbs = normalizedLimbs
    }

    /// The value's `UInt` words, least significant first, with no leading zero words.
    /// Zero has none.
    public var limbArray: [UInt] { limbs }

    /// Builds a value from `UInt` words, least significant first. Leading zero words are dropped.
    public init(words: [UInt]) {
        self.init(limbs: words)
    }

    /// Whether the value is zero.
    public var isZero: Bool { limbs.isEmpty }

    /// Whether the lowest bit is clear.
    public var isEven: Bool { limbs.first.map { $0 & 1 == 0 } ?? true }

    /// The number of bits needed to write the value: `0` for zero, `1` for one, `8` for 255.
    /// (Not `bitWidth`, which for a `BinaryInteger` counts whole words.)
    public var significantBitCount: Int { Limbs.bitWidth(limbs) }

    /// Whether the bit at `index` (0 is the least significant) is set.
    public func bit(at index: Int) -> Bool {
        index >= 0 && Limbs.bit(limbs, at: index)
    }

    /// `self - other`, or ``BigIntegerError/negativeDifference`` when `other > self`.
    /// The `-` operator returns `0` in that case.
    public func subtractingChecked(_ other: BigUInt) -> Result<BigUInt, BigIntegerError> {
        self < other ? .failure(.negativeDifference) : .success(BigUInt(normalizedLimbs: Limbs.subtract(limbs, other.limbs)))
    }

    /// `self` raised to `exponent`, by repeated squaring. A negative exponent counts as zero.
    public func power(_ exponent: Int) -> BigUInt {
        var (result, base, remaining) = (BigUInt(1), self, Swift.max(exponent, 0))
        while remaining > 0 {
            if remaining & 1 == 1 {
                result *= base
            }
            remaining >>= 1
            if remaining > 0 {
                base *= base
            }
        }
        return result
    }
}

/// Why a big-integer operation has no answer.
public enum BigIntegerError: Error, Sendable, Hashable {
    /// An unsigned subtraction would go below zero.
    case negativeDifference
    /// The value needs `required` bytes but only `available` were allowed.
    case doesNotFit(required: Int, available: Int)
}

// MARK: - Comparable, literals

// Written out rather than synthesised: `BinaryInteger`'s generic heterogeneous `==` would
// otherwise witness `Equatable`, and it compares through conversions that call `==` again.
extension BigUInt: Comparable {
    public static func == (lhs: BigUInt, rhs: BigUInt) -> Bool {
        lhs.limbs == rhs.limbs
    }

    public static func < (lhs: BigUInt, rhs: BigUInt) -> Bool {
        Limbs.compare(lhs.limbs, rhs.limbs) < 0
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(limbs)
    }
}

extension BigUInt: ExpressibleByIntegerLiteral {
    /// Literals up to `UInt64.max`. Larger constants: `BigUInt("…")` or `BigUInt(hex: "…")`.
    public init(integerLiteral value: UInt64) {
        self.init(value)
    }
}

// MARK: - Arithmetic

extension BigUInt: Numeric {
    public static func + (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        BigUInt(normalizedLimbs: Limbs.add(lhs.limbs, rhs.limbs))
    }

    public static func += (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs + rhs
    }

    /// Truncated subtraction: `0` when `rhs > lhs`. See ``subtractingChecked(_:)``.
    public static func - (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        lhs <= rhs ? .zero : BigUInt(normalizedLimbs: Limbs.subtract(lhs.limbs, rhs.limbs))
    }

    public static func -= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs - rhs
    }

    public static func * (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        BigUInt(normalizedLimbs: Limbs.multiply(lhs.limbs, rhs.limbs))
    }

    public static func *= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs * rhs
    }

    public var magnitude: BigUInt { self }

    public init?<T: BinaryInteger>(exactly source: T) {
        guard source >= 0 else { return nil }
        self.init(limbs: Array(source.words))
    }
}

extension BigUInt {
    /// `(quotient, remainder)` in one pass of Algorithm D. Division by zero gives `(0, self)`.
    public func quotientAndRemainder(dividingBy divisor: BigUInt) -> (quotient: BigUInt, remainder: BigUInt) {
        guard !divisor.isZero else { return (.zero, self) }
        let (quotient, remainder) = Limbs.divide(limbs, by: divisor.limbs)
        return (BigUInt(normalizedLimbs: quotient), BigUInt(normalizedLimbs: remainder))
    }

    /// Truncated quotient; `0` when `rhs` is zero.
    public static func / (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        lhs.quotientAndRemainder(dividingBy: rhs).quotient
    }

    public static func /= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs / rhs
    }

    /// Remainder; `lhs` itself when `rhs` is zero.
    public static func % (lhs: BigUInt, rhs: BigUInt) -> BigUInt {
        lhs.quotientAndRemainder(dividingBy: rhs).remainder
    }

    public static func %= (lhs: inout BigUInt, rhs: BigUInt) {
        lhs = lhs % rhs
    }
}
