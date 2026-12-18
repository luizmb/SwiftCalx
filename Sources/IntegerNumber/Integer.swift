// SPDX-License-Identifier: Apache-2.0

/// Spelled-out name for ``ℤ``.
public typealias Integer = ℤ

/// The integers as a ring: `+`, `-` and `*` are closed and exact, and division is
/// Euclidean (a quotient and a remainder) rather than a field inverse.
///
/// `ℤ` sits beside `ℝ` (in `RealNumber`) and deliberately does not conform to it: integer
/// division isn't closed (`7 / 2` has no integer answer, only a quotient `3` and a remainder
/// `1`), and integers have no NaN, no epsilon, no `eⁿ` and no square root. A rational or
/// decimal type built on top of an integer can conform to `ℝ` the way `Decimal` does.
///
/// Every `BinaryInteger` already has the ring operations, `quotientAndRemainder(dividingBy:)`
/// and `isMultiple(of:)`. `ℤ` adds what those leave out:
///
/// - ``divided(by:)``: a quotient and remainder that can't trap, as a `Result`;
/// - ``euclideanDivided(by:)``: the same, with a remainder that is never negative;
/// - ``gcd(_:)`` and, for signed types, ``extendedGCD(_:)`` (Bézout coefficients).
///
/// `Int`, `UInt` and the fixed-width integer types conform; so do `BigUInt` and `BigInt`
/// from the `BigInteger` product.
public protocol ℤ: BinaryInteger, Sendable {
    /// `self` divided by `divisor`, truncated toward zero, or why it can't be.
    ///
    /// The quotient and remainder satisfy `quotient * divisor + remainder == self`, with
    /// `remainder` carrying the sign of `self` (Swift's `/` and `%`). Fails with
    /// ``IntegerDivisionError/divisionByZero`` when `divisor` is zero, and for fixed-width
    /// signed types with ``IntegerDivisionError/overflow`` on `min / -1`.
    func divided(by divisor: Self) -> Result<QuotientAndRemainder<Self>, IntegerDivisionError>
}

/// The result of an integer division: `quotient * divisor + remainder == dividend`.
public struct QuotientAndRemainder<N: ℤ>: Sendable, Hashable {
    /// How many whole times the divisor goes into the dividend.
    public let quotient: N
    /// What is left over.
    public let remainder: N

    /// Pairs a quotient with its remainder.
    public init(quotient: N, remainder: N) {
        self.quotient = quotient
        self.remainder = remainder
    }
}

/// Why an integer division has no answer.
public enum IntegerDivisionError: Error, Sendable, Hashable {
    /// The divisor is zero.
    case divisionByZero
    /// The quotient doesn't fit the type: `Int.min / -1` and its fixed-width siblings.
    case overflow
}

public extension ℤ {
    func divided(by divisor: Self) -> Result<QuotientAndRemainder<Self>, IntegerDivisionError> {
        guard divisor != 0 else { return .failure(.divisionByZero) }
        let (quotient, remainder) = quotientAndRemainder(dividingBy: divisor)
        return .success(QuotientAndRemainder(quotient: quotient, remainder: remainder))
    }

    /// Euclidean division: like ``divided(by:)``, but the remainder is always in
    /// `0 ..< |divisor|`, so `-7` divided by `2` is `-4` remainder `1` (not `-3` remainder `-1`).
    ///
    /// This is the division modular arithmetic wants: the remainder is the residue.
    func euclideanDivided(by divisor: Self) -> Result<QuotientAndRemainder<Self>, IntegerDivisionError> {
        divided(by: divisor).map { truncated in
            guard truncated.remainder < 0 else { return truncated }
            return divisor < 0
                ? QuotientAndRemainder(quotient: truncated.quotient + 1, remainder: truncated.remainder - divisor)
                : QuotientAndRemainder(quotient: truncated.quotient - 1, remainder: truncated.remainder + divisor)
        }
    }

    /// The greatest common divisor of `self` and `other`, by Euclid's algorithm.
    ///
    /// Returned as a magnitude, so `Int.min.gcd(0)` is `UInt(Int.max) + 1` instead of an
    /// overflow. `gcd(0, 0)` is `0`.
    ///
    /// ```swift
    /// 12.gcd(-18)   // 6
    /// ```
    func gcd(_ other: Self) -> Magnitude {
        var (lhs, rhs) = (magnitude, other.magnitude)
        while rhs != 0 {
            (lhs, rhs) = (rhs, lhs % rhs)
        }
        return lhs
    }
}

public extension ℤ where Self: FixedWidthInteger {
    func divided(by divisor: Self) -> Result<QuotientAndRemainder<Self>, IntegerDivisionError> {
        guard divisor != 0 else { return .failure(.divisionByZero) }
        let (quotient, quotientOverflow) = dividedReportingOverflow(by: divisor)
        let (remainder, remainderOverflow) = remainderReportingOverflow(dividingBy: divisor)
        return quotientOverflow || remainderOverflow
            ? .failure(.overflow)
            : .success(QuotientAndRemainder(quotient: quotient, remainder: remainder))
    }
}

/// Bézout coefficients: `lhs * x + rhs * y == gcd`.
public struct BezoutIdentity<N: ℤ & SignedInteger>: Sendable, Hashable {
    /// The greatest common divisor, never negative.
    public let gcd: N
    /// The coefficient of the left operand.
    public let x: N
    /// The coefficient of the right operand.
    public let y: N

    /// Bundles a gcd with its coefficients.
    public init(gcd: N, x: N, y: N) {
        self.gcd = gcd
        self.x = x
        self.y = y
    }
}

public extension ℤ where Self: SignedInteger {
    /// The extended Euclidean algorithm: the gcd of `self` and `other` together with
    /// `x`, `y` such that `self * x + other * y == gcd`.
    ///
    /// This is how a modular inverse is found: when `gcd == 1`, `x` is the inverse of
    /// `self` modulo `other`. The coefficients satisfy `|x| ≤ |other / gcd|` and
    /// `|y| ≤ |self / gcd|`, so they never overflow a fixed-width type unless an operand
    /// is that type's `min`.
    ///
    /// ```swift
    /// 240.extendedGCD(46)   // gcd 2, x -9, y 47: 240·(-9) + 46·47 = 2
    /// ```
    func extendedGCD(_ other: Self) -> BezoutIdentity<Self> {
        var (oldR, r) = (self, other)
        var (oldX, x) = (1 as Self, 0 as Self)
        var (oldY, y) = (0 as Self, 1 as Self)
        while r != 0 {
            let quotient = oldR / r
            (oldR, r) = (r, oldR - quotient * r)
            (oldX, x) = (x, oldX - quotient * x)
            (oldY, y) = (y, oldY - quotient * y)
        }
        return oldR < 0
            ? BezoutIdentity(gcd: 0 - oldR, x: 0 - oldX, y: 0 - oldY)
            : BezoutIdentity(gcd: oldR, x: oldX, y: oldY)
    }
}

extension Int: ℤ {}
extension Int8: ℤ {}
extension Int16: ℤ {}
extension Int32: ℤ {}
extension Int64: ℤ {}
extension UInt: ℤ {}
extension UInt8: ℤ {}
extension UInt16: ℤ {}
extension UInt32: ℤ {}
extension UInt64: ℤ {}
