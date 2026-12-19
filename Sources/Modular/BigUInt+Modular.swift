// SPDX-License-Identifier: Apache-2.0

import BigInteger
import DataStructure
import IntegerNumber

public extension BigUInt {
    /// The `x` in `0 ..< modulus` with `self · x ≡ 1 (mod modulus)`. Fails with
    /// ``ModularError/notInvertible`` when `self` and `modulus` share a factor, and
    /// ``ModularError/zeroModulus`` for a zero modulus.
    ///
    /// An odd modulus uses the binary extended Euclidean algorithm: halvings and subtractions
    /// in place, a handful of allocations whatever the size. An even modulus uses the classic
    /// extended Euclidean algorithm on `BigInt`, which allocates on every step.
    ///
    /// ```swift
    /// BigUInt(3).inverse(modulo: 11)    // .success(4): 3·4 = 12 ≡ 1
    /// ```
    func inverse(modulo modulus: BigUInt) -> Result<BigUInt, ModularError> {
        guard !modulus.isZero else { return .failure(.zeroModulus) }
        guard modulus != 1 else { return .success(.zero) }
        let reduced = self % modulus
        guard modulus.isEven else {
            return BinaryInverse.inverse(of: reduced.limbArray, modulo: modulus.limbArray).map(BigUInt.init(words:))
        }
        let bezout = BigInt(reduced).extendedGCD(BigInt(modulus))
        guard bezout.gcd == 1 else { return .failure(.notInvertible) }
        return .success(bezout.x.isNegative ? modulus - bezout.x.magnitude : bezout.x.magnitude)
    }

    /// `self^exponent mod modulus`, for any non-zero modulus.
    ///
    /// An odd modulus goes through a ``MontgomeryContext`` built for this one call; when the
    /// same modulus is used again, build the context once and call its `power`. An even
    /// modulus falls back to square-and-multiply with a long division per step.
    func power(_ exponent: BigUInt, modulo modulus: BigUInt) -> Result<BigUInt, ModularError> {
        guard !modulus.isZero else { return .failure(.zeroModulus) }
        guard modulus.isEven else { return MontgomeryContext.make(modulus: modulus).map { $0.power(self, exponent) } }
        var (result, base) = (BigUInt(1) % modulus, self % modulus)
        for index in 0..<exponent.significantBitCount {
            if exponent.bit(at: index) {
                result = result * base % modulus
            }
            base = base * base % modulus
        }
        return .success(result)
    }
}

// MARK: - Primality

public extension BigUInt {
    /// The Miller–Rabin test with the given witnesses.
    ///
    /// `false` means certainly composite. `true` means no witness found it composite: with
    /// `k` random witnesses a composite slips through with probability at most `4^−k`, and
    /// some fixed witness sets are exact below a bound (the first 12 primes decide every
    /// `n < 3.18 · 10²³`). Values below 2 are not prime; small primes and their multiples are
    /// settled by trial division first.
    func isProbablePrime(witnesses: [BigUInt]) -> Bool {
        guard self >= 2 else { return false }
        if let small = Self.smallPrimes.first(where: { isMultiple(of: $0) }) {
            return self == small
        }
        guard case let .success(context) = MontgomeryContext.make(modulus: self) else { return false }
        let minusOne = self - 1
        let twos = minusOne.trailingZeroBitCount
        let odd = minusOne >> twos
        let (one, negativeOne) = (context.one, context.residue(minusOne))
        return witnesses.allSatisfy { witness in
            let base = witness % self
            guard base > 1, base < minusOne else { return true }
            var x = context.power(context.residue(base), odd)
            guard x != one, x != negativeOne else { return true }
            for _ in 1..<Swift.max(twos, 1) {
                x = context.multiply(x, x)
                if x == negativeOne {
                    return true
                }
            }
            return false
        }
    }

    /// The Miller–Rabin test with `rounds` witnesses drawn from `generator`: a composite
    /// passes with probability at most `4^−rounds`. The generator is a parameter, so a
    /// seeded one makes the answer reproducible.
    func isProbablePrime<G: RandomNumberGenerator>(rounds: Int, using generator: inout G) -> Bool {
        guard self > 4 else { return self == 2 || self == 3 }
        var witnesses: [BigUInt] = []
        for _ in 0..<Swift.max(rounds, 0) {
            witnesses.append(BigUInt.random(in: 2...self - 2, using: &generator))
        }
        return isProbablePrime(witnesses: witnesses)
    }

    /// ``isProbablePrime(rounds:using:)`` as a `Gen`: the witnesses are drawn when it runs, from
    /// the generator it's run with.
    ///
    /// ```swift
    /// var rng = SplitMix64(seed: 7)
    /// n.isProbablePrime(rounds: 40).runInPlace(&rng)
    /// ```
    func isProbablePrime<R: RandomNumberGenerator & Sendable>(rounds: Int) -> Gen<R, Bool> {
        Gen<R, Bool> { rng in isProbablePrime(rounds: rounds, using: &rng) }
    }

    /// The first twelve primes: Miller–Rabin with these as witnesses is exact below
    /// 318 665 857 834 031 151 167 461 (≈ 3.18 · 10²³; Sorenson & Webster, 2015).
    static let firstTwelvePrimes: [BigUInt] = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37]

    private static let smallPrimes: [BigUInt] = [
        2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97,
        101, 103, 107, 109, 113, 127, 131, 137, 139, 149, 151, 157, 163, 167, 173, 179, 181, 191, 193, 197, 199
    ]
}
