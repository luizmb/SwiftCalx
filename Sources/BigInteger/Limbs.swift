// SPDX-License-Identifier: Apache-2.0

// Kernels over little-endian `[UInt]` limb arrays: the least significant limb first.
// "Normalised" means no trailing (most significant) zero limbs; zero is the empty array.
// Every kernel returns normalised limbs. They are imperative buffer loops on purpose: this is
// the hot path, and each one is pure from the outside (inputs by value, a new array out).

typealias Limb = UInt

enum Limbs {
    /// Below this many limbs in the shorter operand, schoolbook multiplication beats Karatsuba.
    /// Measured in release on x86_64: schoolbook still wins at 128 limbs (17 µs against 20 µs),
    /// Karatsuba wins from about 192 (39 µs against 49 µs) and by 1.8× at 1024. 96 limbs is
    /// 6144 bits on 64-bit targets, so 3072-bit SRP values always take the schoolbook path.
    static let karatsubaThreshold = 96

    static func normalize(_ limbs: inout [Limb]) {
        while limbs.last == 0 {
            limbs.removeLast()
        }
    }

    static func normalized(_ limbs: [Limb]) -> [Limb] {
        var copy = limbs
        normalize(&copy)
        return copy
    }

    /// Three-way comparison of normalised limbs: negative, zero or positive.
    static func compare(_ lhs: [Limb], _ rhs: [Limb]) -> Int {
        guard lhs.count == rhs.count else { return lhs.count < rhs.count ? -1 : 1 }
        for index in lhs.indices.reversed() where lhs[index] != rhs[index] {
            return lhs[index] < rhs[index] ? -1 : 1
        }
        return 0
    }

    static func add(_ lhs: [Limb], _ rhs: [Limb]) -> [Limb] {
        let (long, short) = lhs.count >= rhs.count ? (lhs, rhs) : (rhs, lhs)
        guard !short.isEmpty else { return long }
        var result = [Limb](repeating: 0, count: long.count + 1)
        var carry: Limb = 0
        for index in long.indices {
            let (partial, overflow) = long[index].addingReportingOverflow(index < short.count ? short[index] : 0)
            let (sum, carryOverflow) = partial.addingReportingOverflow(carry)
            result[index] = sum
            carry = (overflow ? 1 : 0) + (carryOverflow ? 1 : 0)
        }
        result[long.count] = carry
        normalize(&result)
        return result
    }

    /// `lhs - rhs` for `lhs ≥ rhs`.
    static func subtract(_ lhs: [Limb], _ rhs: [Limb]) -> [Limb] {
        var result = lhs
        var borrow: Limb = 0
        for index in lhs.indices {
            guard index < rhs.count || borrow != 0 else { break }
            let (partial, overflow) = lhs[index].subtractingReportingOverflow(index < rhs.count ? rhs[index] : 0)
            let (difference, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
            result[index] = difference
            borrow = overflow || borrowOverflow ? 1 : 0
        }
        normalize(&result)
        return result
    }

    static func multiply(_ lhs: [Limb], _ rhs: [Limb]) -> [Limb] {
        guard !lhs.isEmpty, !rhs.isEmpty else { return [] }
        return min(lhs.count, rhs.count) < karatsubaThreshold ? schoolbook(lhs, rhs) : karatsuba(lhs, rhs)
    }

    static func schoolbook(_ lhs: [Limb], _ rhs: [Limb]) -> [Limb] {
        var result = [Limb](repeating: 0, count: lhs.count + rhs.count)
        result.withUnsafeMutableBufferPointer { out in
            lhs.withUnsafeBufferPointer { left in
                rhs.withUnsafeBufferPointer { right in
                    for row in left.indices where left[row] != 0 {
                        var carry: Limb = 0
                        for column in right.indices {
                            (carry, out[row + column]) = multiplyAdd(left[row], right[column], out[row + column], carry)
                        }
                        out[row + right.count] = carry
                    }
                }
            }
        }
        normalize(&result)
        return result
    }

    /// `a · b + c + d` as a two-limb `(high, low)`. Never overflows: at most `(2⁶⁴ − 1)² + 2(2⁶⁴ − 1) = 2¹²⁸ − 1`.
    @inline(__always)
    static func multiplyAdd(_ factor: Limb, _ other: Limb, _ addend: Limb, _ carry: Limb) -> (high: Limb, low: Limb) {
        let (high, low) = factor.multipliedFullWidth(by: other)
        let (partial, overflow) = low.addingReportingOverflow(addend)
        let (sum, carryOverflow) = partial.addingReportingOverflow(carry)
        return (high &+ (overflow ? 1 : 0) &+ (carryOverflow ? 1 : 0), sum)
    }

    /// Karatsuba: three half-size products instead of four. Unbalanced operands are fine:
    /// a missing high half is empty, and the recursion falls back to schoolbook below the threshold.
    static func karatsuba(_ lhs: [Limb], _ rhs: [Limb]) -> [Limb] {
        let half = (max(lhs.count, rhs.count) + 1) / 2
        let (lhsLow, lhsHigh) = split(lhs, at: half)
        let (rhsLow, rhsHigh) = split(rhs, at: half)
        let low = multiply(lhsLow, rhsLow)
        let high = multiply(lhsHigh, rhsHigh)
        let cross = subtract(subtract(multiply(add(lhsLow, lhsHigh), add(rhsLow, rhsHigh)), low), high)
        return add(add(low, shiftedLeft(cross, limbs: half)), shiftedLeft(high, limbs: 2 * half))
    }

    static func split(_ limbs: [Limb], at index: Int) -> (low: [Limb], high: [Limb]) {
        guard index < limbs.count else { return (limbs, []) }
        return (normalized(Array(limbs[..<index])), Array(limbs[index...]))
    }

    static func shiftedLeft(_ limbs: [Limb], limbs count: Int) -> [Limb] {
        limbs.isEmpty ? [] : [Limb](repeating: 0, count: count) + limbs
    }

    static func shiftedLeft(_ limbs: [Limb], bits: Int) -> [Limb] {
        guard !limbs.isEmpty else { return [] }
        let (limbShift, bitShift) = bits.quotientAndRemainder(dividingBy: Limb.bitWidth)
        var result = [Limb](repeating: 0, count: limbs.count + limbShift + 1)
        for index in limbs.indices {
            // Smart shifts: `x >> 64` is 0, so a whole-limb shift needs no special case.
            result[index + limbShift] |= limbs[index] << bitShift
            result[index + limbShift + 1] |= limbs[index] >> (Limb.bitWidth - bitShift)
        }
        normalize(&result)
        return result
    }

    static func shiftedRight(_ limbs: [Limb], bits: Int) -> [Limb] {
        let (limbShift, bitShift) = bits.quotientAndRemainder(dividingBy: Limb.bitWidth)
        guard limbShift < limbs.count else { return [] }
        var result = [Limb](repeating: 0, count: limbs.count - limbShift)
        for index in result.indices {
            let source = index + limbShift
            let carried = source + 1 < limbs.count ? limbs[source + 1] << (Limb.bitWidth - bitShift) : 0
            result[index] = limbs[source] >> bitShift | carried
        }
        normalize(&result)
        return result
    }

    /// Division by one limb, `divisor ≠ 0`.
    static func divide(_ limbs: [Limb], by divisor: Limb) -> (quotient: [Limb], remainder: Limb) {
        var quotient = [Limb](repeating: 0, count: limbs.count)
        var remainder: Limb = 0
        for index in limbs.indices.reversed() {
            (quotient[index], remainder) = divisor.dividingFullWidth((remainder, limbs[index]))
        }
        normalize(&quotient)
        return (quotient, remainder)
    }

    /// `limbs · multiplier + addend`, in place: the step a digit-by-digit parser takes.
    static func multiplyAdd(_ limbs: inout [Limb], multiplier: Limb, addend: Limb) {
        var carry = addend
        for index in limbs.indices {
            (carry, limbs[index]) = multiplyAdd(limbs[index], multiplier, 0, carry)
        }
        if carry != 0 {
            limbs.append(carry)
        }
    }

    /// Knuth's Algorithm D (TAOCP vol. 2, §4.3.1): long division of normalised limbs,
    /// `divisor ≠ 0`. Estimates each quotient limb from the top two limbs of the remainder,
    /// corrects it at most twice, then multiplies and subtracts (adding back on the rare overshoot).
    static func divide(_ dividend: [Limb], by divisor: [Limb]) -> (quotient: [Limb], remainder: [Limb]) {
        guard compare(dividend, divisor) >= 0 else { return ([], dividend) }
        guard divisor.count > 1 else {
            let (quotient, remainder) = divide(dividend, by: divisor[0])
            return (quotient, remainder == 0 ? [] : [remainder])
        }
        // D1: shift so the divisor's top limb has its top bit set.
        let shift = divisor[divisor.count - 1].leadingZeroBitCount
        let normalizedDivisor = shiftedLeft(divisor, bits: shift)
        let shiftedDividend = shiftedLeft(dividend, bits: shift)
        var remainder = shiftedDividend + [Limb](repeating: 0, count: dividend.count + 1 - shiftedDividend.count)
        let divisorCount = normalizedDivisor.count
        var quotient = [Limb](repeating: 0, count: dividend.count - divisorCount + 1)
        for position in quotient.indices.reversed() {
            let estimate = estimateQuotientLimb(remainder, at: position, divisor: normalizedDivisor)
            quotient[position] = multiplySubtract(&remainder, at: position, divisor: normalizedDivisor, estimate: estimate)
        }
        normalize(&quotient)
        return (quotient, shiftedRight(normalized(Array(remainder[..<divisorCount])), bits: shift))
    }

    // D3: the quotient limb estimate from the remainder's top three limbs and the divisor's
    // top two. Never too small, and at most one too large afterwards.
    private static func estimateQuotientLimb(_ remainder: [Limb], at position: Int, divisor: [Limb]) -> Limb {
        let count = divisor.count
        let (top, next) = (divisor[count - 1], divisor[count - 2])
        let (high, middle, low) = (remainder[position + count], remainder[position + count - 1], remainder[position + count - 2])
        var (estimate, rest, restOverflow): (Limb, Limb, Bool)
        if high >= top {
            estimate = Limb.max
            (rest, restOverflow) = middle.addingReportingOverflow(top)
        } else {
            (estimate, rest) = top.dividingFullWidth((high, middle))
            restOverflow = false
        }
        while !restOverflow, isGreater(estimate.multipliedFullWidth(by: next), than: (rest, low)) {
            estimate -= 1
            (rest, restOverflow) = rest.addingReportingOverflow(top)
        }
        return estimate
    }

    // D4–D6: remainder[position...] -= estimate · divisor; add back once if that went negative.
    private static func multiplySubtract(_ remainder: inout [Limb], at position: Int, divisor: [Limb], estimate: Limb) -> Limb {
        var (carry, borrow): (Limb, Limb) = (0, 0)
        for index in divisor.indices {
            let (high, low) = multiplyAdd(estimate, divisor[index], 0, carry)
            carry = high
            let (partial, overflow) = remainder[position + index].subtractingReportingOverflow(low)
            let (difference, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
            remainder[position + index] = difference
            borrow = (overflow ? 1 : 0) + (borrowOverflow ? 1 : 0)
        }
        let top = position + divisor.count
        let (partial, overflow) = remainder[top].subtractingReportingOverflow(carry)
        let (difference, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
        remainder[top] = difference
        guard overflow || borrowOverflow else { return estimate }
        var addCarry: Limb = 0
        for index in divisor.indices {
            let (sum, sumOverflow) = remainder[position + index].addingReportingOverflow(divisor[index])
            let (total, carryOverflow) = sum.addingReportingOverflow(addCarry)
            remainder[position + index] = total
            addCarry = (sumOverflow ? 1 : 0) + (carryOverflow ? 1 : 0)
        }
        remainder[top] &+= addCarry
        return estimate - 1
    }

    private static func isGreater(_ lhs: (high: Limb, low: Limb), than rhs: (Limb, Limb)) -> Bool {
        lhs.high > rhs.0 || (lhs.high == rhs.0 && lhs.low > rhs.1)
    }

    static func bitWidth(_ limbs: [Limb]) -> Int {
        limbs.last.map { limbs.count * Limb.bitWidth - $0.leadingZeroBitCount } ?? 0
    }

    static func bit(_ limbs: [Limb], at index: Int) -> Bool {
        let (limb, bit) = index.quotientAndRemainder(dividingBy: Limb.bitWidth)
        return limb < limbs.count && limbs[limb] >> bit & 1 == 1
    }
}
