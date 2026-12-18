// SPDX-License-Identifier: Apache-2.0

/// Inversion modulo an odd number with no division: the binary extended Euclidean algorithm
/// (Hankerson, Menezes & Vanstone, *Guide to Elliptic Curve Cryptography*, Algorithm 2.22).
///
/// It keeps `u ≡ x₁·a` and `v ≡ x₂·a (mod N)`, starting from `u = a`, `v = N`, and shrinks `u`
/// and `v` by halving and subtracting until one of them is 1. Halving `x` mod N is `x / 2` or
/// `(x + N) / 2`, which is why N must be odd. Everything happens in place on four `count`-word
/// buffers from one temporary allocation; the only heap allocation is the returned array.
enum BinaryInverse {
    /// `value⁻¹ mod modulus` as `modulus.count` words, or ``ModularError/notInvertible`` when
    /// they share a factor. `modulus` odd and above 1, `value < modulus`, both normalised words.
    static func inverse(of value: [UInt], modulo modulus: [UInt]) -> Result<[UInt], ModularError> {
        let count = modulus.count
        return withUnsafeTemporaryAllocation(of: UInt.self, capacity: 4 * count) { workspace in
            value.withUnsafeBufferPointer { value in
                modulus.withUnsafeBufferPointer { modulus in
                    inverse(of: value, modulo: modulus, workspace: workspace)
                }
            }
        }
    }

    private static func inverse(
        of value: UnsafeBufferPointer<UInt>,
        modulo modulus: UnsafeBufferPointer<UInt>,
        workspace: UnsafeMutableBufferPointer<UInt>
    ) -> Result<[UInt], ModularError> {
        let count = modulus.count
        let (u, v) = (slice(workspace, 0, count), slice(workspace, 1, count))
        let (x1, x2) = (slice(workspace, 2, count), slice(workspace, 3, count))
        for index in 0..<count {
            u[index] = index < value.count ? value[index] : 0
            v[index] = modulus[index]
            x1[index] = index == 0 ? 1 : 0
            x2[index] = 0
        }
        guard !isZero(u) else { return .failure(.notInvertible) }
        while !isOne(u), !isOne(v) {
            while u[0] & 1 == 0 {
                halve(u, top: 0)
                halveModulo(x1, modulus)
            }
            while v[0] & 1 == 0 {
                halve(v, top: 0)
                halveModulo(x2, modulus)
            }
            if isBelow(u, v) {
                _ = subtract(v, UnsafeBufferPointer(u))
                subtractModulo(x2, UnsafeBufferPointer(x1), modulus)
            } else {
                _ = subtract(u, UnsafeBufferPointer(v))
                // u = v > 1 means they've met at a common factor: no inverse.
                guard !isZero(u) else { return .failure(.notInvertible) }
                subtractModulo(x1, UnsafeBufferPointer(x2), modulus)
            }
        }
        return .success(Array(isOne(u) ? x1 : x2))
    }

    // MARK: Fixed-width, in place

    private static func slice(
        _ workspace: UnsafeMutableBufferPointer<UInt>,
        _ index: Int,
        _ count: Int
    ) -> UnsafeMutableBufferPointer<UInt> {
        UnsafeMutableBufferPointer(rebasing: workspace[index * count..<(index + 1) * count])
    }

    private static func isZero(_ words: UnsafeMutableBufferPointer<UInt>) -> Bool {
        words.allSatisfy { $0 == 0 }
    }

    private static func isOne(_ words: UnsafeMutableBufferPointer<UInt>) -> Bool {
        words[0] == 1 && words.dropFirst().allSatisfy { $0 == 0 }
    }

    private static func isBelow(_ lhs: UnsafeMutableBufferPointer<UInt>, _ rhs: UnsafeMutableBufferPointer<UInt>) -> Bool {
        for index in lhs.indices.reversed() where lhs[index] != rhs[index] {
            return lhs[index] < rhs[index]
        }
        return false
    }

    /// `words = (top · 2^(w·count) + words) / 2`.
    private static func halve(_ words: UnsafeMutableBufferPointer<UInt>, top: UInt) {
        let shift = UInt.bitWidth - 1
        for index in words.indices {
            let next = index + 1 < words.count ? words[index + 1] : top
            words[index] = words[index] >> 1 | next << shift
        }
    }

    /// `x = x / 2 mod N`: `x / 2` when even, `(x + N) / 2` when odd (the sum's carry goes back in on top).
    private static func halveModulo(_ words: UnsafeMutableBufferPointer<UInt>, _ modulus: UnsafeBufferPointer<UInt>) {
        halve(words, top: words[0] & 1 == 0 ? 0 : add(words, modulus))
    }

    /// `x = x − y mod N`, for `x, y < N`.
    private static func subtractModulo(
        _ words: UnsafeMutableBufferPointer<UInt>,
        _ other: UnsafeBufferPointer<UInt>,
        _ modulus: UnsafeBufferPointer<UInt>
    ) {
        if subtract(words, other) == 1 {
            _ = add(words, modulus)
        }
    }

    /// `words += other`, returning the carry out.
    private static func add(_ words: UnsafeMutableBufferPointer<UInt>, _ other: UnsafeBufferPointer<UInt>) -> UInt {
        var carry: UInt = 0
        for index in words.indices {
            let (partial, overflow) = words[index].addingReportingOverflow(other[index])
            let (sum, carryOverflow) = partial.addingReportingOverflow(carry)
            words[index] = sum
            carry = overflow || carryOverflow ? 1 : 0
        }
        return carry
    }

    /// `words -= other`, wrapping, returning the borrow out.
    private static func subtract(_ words: UnsafeMutableBufferPointer<UInt>, _ other: UnsafeBufferPointer<UInt>) -> UInt {
        var borrow: UInt = 0
        for index in words.indices {
            let (partial, overflow) = words[index].subtractingReportingOverflow(other[index])
            let (difference, borrowOverflow) = partial.subtractingReportingOverflow(borrow)
            words[index] = difference
            borrow = overflow || borrowOverflow ? 1 : 0
        }
        return borrow
    }
}
