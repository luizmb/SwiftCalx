// SPDX-License-Identifier: Apache-2.0

import IntegerNumber

/// An arbitrary-precision signed integer: a sign and a ``BigUInt`` magnitude.
///
/// Zero is never negative, so equal values have equal storage. Division truncates toward
/// zero and the remainder takes the dividend's sign, as for `Int`. Bitwise operators and
/// `>>` behave as on an infinitely sign-extended two's complement number: `-1 >> 5 == -1`,
/// `~x == -x - 1`.
///
/// Division by zero doesn't trap: `a / 0 == 0` and `a % 0 == a`, so
/// `(a / b) * b + a % b == a` holds for every `b`. `divided(by:)` returns
/// `divisionByZero` instead.
///
/// ```swift
/// let a = BigInt(-7)
/// a / 2          // -3
/// a % 2          // -1
/// a.euclideanDivided(by: 2)   // quotient -4, remainder 1
/// ```
public struct BigInt: Sendable, Hashable {
    /// The absolute value.
    public let magnitude: BigUInt
    /// Whether the value is below zero. Always `false` for zero.
    public let isNegative: Bool

    /// A value from its sign and magnitude. A negative zero becomes zero.
    public init(isNegative: Bool, magnitude: BigUInt) {
        self.magnitude = magnitude
        self.isNegative = isNegative && !magnitude.isZero
    }

    /// A non-negative value.
    public init(_ magnitude: BigUInt) {
        self.init(isNegative: false, magnitude: magnitude)
    }

    /// Whether the value is zero.
    public var isZero: Bool { magnitude.isZero }
}

// Written out rather than synthesised, as for `BigUInt`.
extension BigInt: Comparable {
    public static func == (lhs: BigInt, rhs: BigInt) -> Bool {
        lhs.isNegative == rhs.isNegative && lhs.magnitude == rhs.magnitude
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(isNegative)
        hasher.combine(magnitude)
    }

    public static func < (lhs: BigInt, rhs: BigInt) -> Bool {
        switch (lhs.isNegative, rhs.isNegative) {
        case (true, false): true
        case (false, true): false
        case (false, false): lhs.magnitude < rhs.magnitude
        case (true, true): rhs.magnitude < lhs.magnitude
        }
    }
}

extension BigInt: ExpressibleByIntegerLiteral {
    /// Literals within `Int64`. Larger constants: `BigInt("…")`.
    public init(integerLiteral value: Int64) {
        self.init(value)
    }
}

// MARK: - Arithmetic

extension BigInt: SignedNumeric {
    public static func + (lhs: BigInt, rhs: BigInt) -> BigInt {
        guard lhs.isNegative != rhs.isNegative else {
            return BigInt(isNegative: lhs.isNegative, magnitude: lhs.magnitude + rhs.magnitude)
        }
        return lhs.magnitude >= rhs.magnitude
            ? BigInt(isNegative: lhs.isNegative, magnitude: lhs.magnitude - rhs.magnitude)
            : BigInt(isNegative: rhs.isNegative, magnitude: rhs.magnitude - lhs.magnitude)
    }

    public static func += (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs + rhs
    }

    public static func - (lhs: BigInt, rhs: BigInt) -> BigInt {
        lhs + -rhs
    }

    public static func -= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs - rhs
    }

    public static prefix func - (operand: BigInt) -> BigInt {
        BigInt(isNegative: !operand.isNegative, magnitude: operand.magnitude)
    }

    public static func * (lhs: BigInt, rhs: BigInt) -> BigInt {
        BigInt(isNegative: lhs.isNegative != rhs.isNegative, magnitude: lhs.magnitude * rhs.magnitude)
    }

    public static func *= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs * rhs
    }

    public init?<T: BinaryInteger>(exactly source: T) {
        self.init(source)
    }
}

extension BigInt {
    /// Truncated division in one pass: the quotient rounds toward zero, the remainder takes
    /// `self`'s sign. Division by zero gives `(0, self)`.
    public func quotientAndRemainder(dividingBy divisor: BigInt) -> (quotient: BigInt, remainder: BigInt) {
        let (quotient, remainder) = magnitude.quotientAndRemainder(dividingBy: divisor.magnitude)
        return (
            BigInt(isNegative: isNegative != divisor.isNegative, magnitude: quotient),
            BigInt(isNegative: isNegative, magnitude: remainder)
        )
    }

    /// Truncated quotient; `0` when `rhs` is zero.
    public static func / (lhs: BigInt, rhs: BigInt) -> BigInt {
        lhs.quotientAndRemainder(dividingBy: rhs).quotient
    }

    public static func /= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs / rhs
    }

    /// Remainder with `lhs`'s sign; `lhs` itself when `rhs` is zero.
    public static func % (lhs: BigInt, rhs: BigInt) -> BigInt {
        lhs.quotientAndRemainder(dividingBy: rhs).remainder
    }

    public static func %= (lhs: inout BigInt, rhs: BigInt) {
        lhs = lhs % rhs
    }

    /// `self` raised to `exponent`, by repeated squaring. A negative exponent counts as zero.
    public func power(_ exponent: Int) -> BigInt {
        BigInt(isNegative: isNegative && exponent & 1 == 1, magnitude: magnitude.power(exponent))
    }
}
