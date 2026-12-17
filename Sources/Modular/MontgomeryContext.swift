// SPDX-License-Identifier: Apache-2.0

import BigInteger

/// Why a modular operation has no answer.
public enum ModularError: Error, Sendable, Hashable {
    /// The modulus is zero: there is no ring ℤ/0ℤ to work in.
    case zeroModulus
    /// Montgomery arithmetic needs an odd modulus (it divides by a power of two, which must be
    /// invertible). `BigUInt.power(_:modulo:)` handles even moduli the slow way.
    case evenModulus
    /// The value shares a factor with the modulus, so it has no inverse.
    case notInvertible
}

/// Everything Montgomery multiplication needs for one odd modulus `N`, computed once.
///
/// Montgomery's trick (*Modular multiplication without trial division*, 1985) keeps each
/// residue `a` as `a·R mod N`, with `R = 2^(w·k)` for a `k`-word modulus. Multiplying two
/// such values and reducing needs only multiplications, additions and shifts, never a long
/// division, which is what makes a 3072-bit `modPow` cheap.
///
/// Build a context once per modulus, then pass it in: directly to the methods here, or as the
/// environment of the `Reader`s on ``Residue``.
///
/// ```swift
/// let context = try MontgomeryContext.make(modulus: 23).get()
/// context.power(5, 3)                 // 10   (5³ = 125 = 5·23 + 10)
/// ```
public struct MontgomeryContext: Sendable, Hashable {
    /// `N`.
    public let modulus: BigUInt
    let modulusLimbs: [UInt]
    /// `−N⁻¹ mod 2^w`, `w` the word size.
    let negatedInverse: UInt
    /// `R² mod N`, padded: converts into Montgomery form with one product.
    let rSquared: [UInt]

    /// `1` in Montgomery form (`R mod N`).
    public let one: Residue

    private init(modulus: BigUInt) {
        self.modulus = modulus
        let limbs = modulus.limbArray
        modulusLimbs = limbs
        negatedInverse = 0 &- Self.inverseModWord(limbs[0])
        let r = BigUInt(1) << (limbs.count * UInt.bitWidth)
        rSquared = Self.padded((r * r % modulus).limbArray, count: limbs.count)
        one = Residue(limbs: Self.padded((r % modulus).limbArray, count: limbs.count))
    }

    /// A context for `modulus`, which must be odd.
    public static func make(modulus: BigUInt) -> Result<MontgomeryContext, ModularError> {
        guard !modulus.isZero else { return .failure(.zeroModulus) }
        guard !modulus.isEven else { return .failure(.evenModulus) }
        return .success(MontgomeryContext(modulus: modulus))
    }

    // MARK: Residues

    /// `value mod N` in Montgomery form.
    public func residue(_ value: BigUInt) -> Residue {
        Residue(limbs: montgomeryProduct(Self.padded((value % modulus).limbArray, count: modulusLimbs.count), rSquared))
    }

    /// The ordinary value of `residue`, in `0 ..< N`.
    public func value(of residue: Residue) -> BigUInt {
        BigUInt(words: montgomeryProduct(residue.limbs, Self.padded([1], count: modulusLimbs.count)))
    }

    /// `a + b mod N`.
    public func add(_ lhs: Residue, _ rhs: Residue) -> Residue {
        var (sum, carry) = Self.add(lhs.limbs, rhs.limbs)
        if carry || !Self.isBelow(sum, modulusLimbs) {
            sum = Self.subtract(sum, modulusLimbs).difference
        }
        return Residue(limbs: sum)
    }

    /// `a − b mod N`.
    public func subtract(_ lhs: Residue, _ rhs: Residue) -> Residue {
        let (difference, borrow) = Self.subtract(lhs.limbs, rhs.limbs)
        return Residue(limbs: borrow ? Self.add(difference, modulusLimbs).sum : difference)
    }

    /// `−a mod N`.
    public func negate(_ residue: Residue) -> Residue {
        subtract(Residue(limbs: Self.padded([], count: modulusLimbs.count)), residue)
    }

    /// `a · b mod N`.
    public func multiply(_ lhs: Residue, _ rhs: Residue) -> Residue {
        Residue(limbs: montgomeryProduct(lhs.limbs, rhs.limbs))
    }

    /// `a^exponent mod N`, by left-to-right sliding-window exponentiation: one squaring per
    /// exponent bit, and one multiplication per window of up to 6 bits from a table of odd powers.
    ///
    /// The table, two result buffers and the product's accumulator share one temporary
    /// workspace, and every product writes into it: the only heap allocation is the returned
    /// residue, whatever the exponent's length.
    public func power(_ base: Residue, _ exponent: BigUInt) -> Residue {
        let bitCount = exponent.significantBitCount
        guard bitCount > 0 else { return one }
        let window = bitCount > 671 ? 6 : bitCount > 239 ? 5 : bitCount > 79 ? 4 : bitCount > 23 ? 3 : 1
        let (count, tableCount) = (modulusLimbs.count, 1 << (window - 1))
        let limbs = withUnsafeTemporaryAllocation(of: UInt.self, capacity: (tableCount + 3) * count + 2) { workspace in
            modulusLimbs.withUnsafeBufferPointer { modulus in
                base.limbs.withUnsafeBufferPointer { base in
                    one.limbs.withUnsafeBufferPointer { one in
                        let layout = PowerWorkspace(workspace, count: count, tableCount: tableCount)
                        fillOddPowers(of: base, in: layout, modulus: modulus)
                        return slidingWindowPower(exponent, bitCount: bitCount, window: window, one: one, in: layout, modulus: modulus)
                    }
                }
            }
        }
        return Residue(limbs: limbs)
    }

    /// `table[k] = base^(2k + 1)`, in Montgomery form; `base²` passes through the first result buffer.
    private func fillOddPowers(of base: UnsafeBufferPointer<UInt>, in layout: PowerWorkspace, modulus: UnsafeBufferPointer<UInt>) {
        _ = layout.table(0).initialize(fromContentsOf: base)
        montgomeryProduct(base, base, modulus: modulus, scratch: layout.scratch, into: layout.result)
        for index in 1..<layout.tableCount {
            montgomeryProduct(
                UnsafeBufferPointer(layout.table(index - 1)),
                UnsafeBufferPointer(layout.result),
                modulus: modulus,
                scratch: layout.scratch,
                into: layout.table(index)
            )
        }
    }

    private func slidingWindowPower(
        _ exponent: BigUInt,
        bitCount: Int,
        window: Int,
        one: UnsafeBufferPointer<UInt>,
        in layout: PowerWorkspace,
        modulus: UnsafeBufferPointer<UInt>
    ) -> [UInt] {
        var (current, spare) = (layout.result, layout.spare)
        _ = current.initialize(fromContentsOf: one)
        // `spare = current · other`, then swap: the result is always in `current`.
        func multiply(by other: UnsafeMutableBufferPointer<UInt>) {
            montgomeryProduct(
                UnsafeBufferPointer(current),
                UnsafeBufferPointer(other),
                modulus: modulus,
                scratch: layout.scratch,
                into: spare
            )
            swap(&current, &spare)
        }
        var index = bitCount - 1
        while index >= 0 {
            guard exponent.bit(at: index) else {
                multiply(by: current)
                index -= 1
                continue
            }
            var low = Swift.max(index - window + 1, 0)
            while !exponent.bit(at: low) {
                low += 1
            }
            var value = 0
            for bit in stride(from: index, through: low, by: -1) {
                multiply(by: current)
                value = value << 1 | (exponent.bit(at: bit) ? 1 : 0)
            }
            multiply(by: layout.table(value >> 1))
            index = low - 1
        }
        return Array(current)
    }

    /// `base^exponent mod N` on ordinary values: in, power, out.
    public func power(_ base: BigUInt, _ exponent: BigUInt) -> BigUInt {
        value(of: power(residue(base), exponent))
    }

    /// The multiplicative inverse of `residue`, when it shares no factor with `N`.
    public func inverse(_ residue: Residue) -> Result<Residue, ModularError> {
        value(of: residue).inverse(modulo: modulus).map(self.residue)
    }

    // MARK: Montgomery product (CIOS)

    /// `a · b · R⁻¹ mod N` for padded `a, b < N`, as a new array: one allocation, the result.
    /// The accumulator lives in a stack buffer.
    func montgomeryProduct(_ lhs: [UInt], _ rhs: [UInt]) -> [UInt] {
        let count = modulusLimbs.count
        return withUnsafeTemporaryAllocation(of: UInt.self, capacity: count + 2) { scratch in
            [UInt](unsafeUninitializedCapacity: count) { out, initializedCount in
                lhs.withUnsafeBufferPointer { left in
                    rhs.withUnsafeBufferPointer { right in
                        modulusLimbs.withUnsafeBufferPointer { modulus in
                            montgomeryProduct(left, right, modulus: modulus, scratch: scratch, into: out)
                        }
                    }
                }
                initializedCount = count
            }
        }
    }

    /// The kernel: writes `a · b · R⁻¹ mod N` into `out`, allocating nothing. Koç, Acar &
    /// Kaliski's coarsely integrated operand scanning: each outer step adds `a[i]·b`, then the
    /// multiple of `N` that zeroes the low word, and shifts one word down. `scratch` holds
    /// `count + 2` words; `out` holds `count` and may not overlap `a` or `b` (`a` and `b` may
    /// be the same buffer, for a square).
    func montgomeryProduct(
        _ left: UnsafeBufferPointer<UInt>,
        _ right: UnsafeBufferPointer<UInt>,
        modulus: UnsafeBufferPointer<UInt>,
        scratch acc: UnsafeMutableBufferPointer<UInt>,
        into out: UnsafeMutableBufferPointer<UInt>
    ) {
        let count = modulus.count
        acc.initialize(repeating: 0)
        for row in 0..<count {
            var carry: UInt = 0
            for column in 0..<count {
                (carry, acc[column]) = Self.multiplyAdd(left[row], right[column], acc[column], carry)
            }
            let (top, topOverflow) = acc[count].addingReportingOverflow(carry)
            (acc[count], acc[count + 1]) = (top, topOverflow ? 1 : 0)

            let factor = acc[0] &* negatedInverse
            carry = Self.multiplyAdd(factor, modulus[0], acc[0], 0).high
            for column in 1..<count {
                (carry, acc[column - 1]) = Self.multiplyAdd(factor, modulus[column], acc[column], carry)
            }
            let (shifted, shiftedOverflow) = acc[count].addingReportingOverflow(carry)
            acc[count - 1] = shifted
            acc[count] = acc[count + 1] &+ (shiftedOverflow ? 1 : 0)
        }
        // The value `acc[count]·B^count + acc[..<count]` is below 2N. Write `acc − N` into
        // `out`; it's the answer unless the value was already below N (no top word, and the
        // low words borrowed), in which case copy the low words instead.
        var borrow: UInt = 0
        for index in 0..<count {
            let (partial, overflow) = acc[index].subtractingReportingOverflow(modulus[index])
            let (difference, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
            out[index] = difference
            borrow = overflow || borrowOverflow ? 1 : 0
        }
        if acc[count] == 0, borrow == 1 {
            for index in 0..<count {
                out[index] = acc[index]
            }
        }
    }

    // MARK: Fixed-width helpers

    @inline(__always)
    private static func multiplyAdd(_ factor: UInt, _ other: UInt, _ addend: UInt, _ carry: UInt) -> (high: UInt, low: UInt) {
        let (high, low) = factor.multipliedFullWidth(by: other)
        let (partial, overflow) = low.addingReportingOverflow(addend)
        let (sum, carryOverflow) = partial.addingReportingOverflow(carry)
        return (high &+ (overflow ? 1 : 0) &+ (carryOverflow ? 1 : 0), sum)
    }

    private static func add(_ lhs: [UInt], _ rhs: [UInt]) -> (sum: [UInt], carry: Bool) {
        var carry: UInt = 0
        let sum = zip(lhs, rhs).map { left, right in
            let (partial, overflow) = left.addingReportingOverflow(right)
            let (total, carryOverflow) = partial.addingReportingOverflow(carry)
            carry = overflow || carryOverflow ? 1 : 0
            return total
        }
        return (sum, carry == 1)
    }

    /// Same-length subtraction, wrapping: the borrow says whether it went below zero.
    private static func subtract(_ lhs: [UInt], _ rhs: [UInt]) -> (difference: [UInt], borrow: Bool) {
        var borrow: UInt = 0
        let difference = zip(lhs, rhs).map { left, right in
            let (partial, overflow) = left.subtractingReportingOverflow(right)
            let (total, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
            borrow = overflow || borrowOverflow ? 1 : 0
            return total
        }
        return (difference, borrow == 1)
    }

    /// Same-length comparison, most significant limb first.
    private static func isBelow(_ lhs: [UInt], _ rhs: [UInt]) -> Bool {
        zip(lhs, rhs).reversed().first { $0 != $1 }.map { $0 < $1 } ?? false
    }

    private static func padded(_ limbs: [UInt], count: Int) -> [UInt] {
        limbs + [UInt](repeating: 0, count: count - limbs.count)
    }

    /// `x⁻¹ mod 2^w` for odd `x`, by Newton's iteration: each step doubles the correct bits,
    /// and `x` itself is already its own inverse to 3 bits, so 6 steps cover 64-bit words.
    private static func inverseModWord(_ value: UInt) -> UInt {
        (0..<6).reduce(value) { inverse, _ in inverse &* (2 &- value &* inverse) }
    }
}

/// `power`'s one temporary allocation, sliced: the odd-powers table (`tableCount` residues),
/// two result buffers it alternates between, and the product's `count + 2`-word accumulator.
/// Pointers into a buffer that lives only for one `power` call; never stored or shared.
private struct PowerWorkspace {
    let words: UnsafeMutableBufferPointer<UInt>
    let count: Int
    let tableCount: Int

    init(_ words: UnsafeMutableBufferPointer<UInt>, count: Int, tableCount: Int) {
        self.words = words
        self.count = count
        self.tableCount = tableCount
    }

    func table(_ index: Int) -> UnsafeMutableBufferPointer<UInt> {
        slice(from: index * count, length: count)
    }

    var result: UnsafeMutableBufferPointer<UInt> { slice(from: tableCount * count, length: count) }
    var spare: UnsafeMutableBufferPointer<UInt> { slice(from: (tableCount + 1) * count, length: count) }
    var scratch: UnsafeMutableBufferPointer<UInt> { slice(from: (tableCount + 2) * count, length: count + 2) }

    private func slice(from start: Int, length: Int) -> UnsafeMutableBufferPointer<UInt> {
        UnsafeMutableBufferPointer(rebasing: words[start..<start + length])
    }
}
