// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import DataStructure
import Testing

/// FP's numeric monoids over the big integers: the same `Monoids` spelling as `Int`, the monoid
/// laws on values far past 64 bits, and agreement with `Int` / `UInt64` where those don't overflow.
@Suite struct BigIntegerMonoidTests {
    typealias USum = BigUInt.Monoids.Sum
    typealias UProduct = BigUInt.Monoids.Product
    typealias UMax = BigUInt.Monoids.Max
    typealias SSum = BigInt.Monoids.Sum
    typealias SProduct = BigInt.Monoids.Product

    let naturals: [BigUInt] = {
        var rng = SplitMix64(seed: 7)
        return Gen<SplitMix64, BigUInt>.bigUInt(bitCount: 300).array(ofCount: 12).runInPlace(&rng)
    }()

    let integers: [BigInt] = {
        var rng = SplitMix64(seed: 8)
        let bound = BigInt(BigUInt(1) << 300)
        return Gen<SplitMix64, BigInt>.bigInt(in: -bound...bound).array(ofCount: 12).runInPlace(&rng)
    }()

    @Test func identitiesAreZeroAndOne() {
        #expect(USum.identity.rawValue == 0)
        #expect(UProduct.identity.rawValue == 1)
        #expect(UMax.identity.rawValue == 0)
        #expect(SSum.identity.rawValue == 0)
        #expect(SProduct.identity.rawValue == 1)
        #expect(mconcat([USum]()).rawValue == 0)
        #expect(mconcat([SProduct]()).rawValue == 1)
    }

    @Test func lawsHoldPastSixtyFourBits() {
        for (a, b, c) in triples(naturals) {
            #expect(isLawful(USum(a), USum(b), USum(c)))
            #expect(isLawful(UProduct(a), UProduct(b), UProduct(c)))
            #expect(isLawful(UMax(a), UMax(b), UMax(c)))
            #expect(UMax.combine(UMax(a), UMax(b)).rawValue == Swift.max(a, b))
        }
        for (a, b, c) in triples(integers) {
            #expect(isLawful(SSum(a), SSum(b), SSum(c)))
            #expect(isLawful(SProduct(a), SProduct(b), SProduct(c)))
        }
    }

    @Test func mconcatIsTheFold() {
        #expect(mconcat(naturals.map { USum($0) }).rawValue == naturals.reduce(0, +))
        #expect(mconcat(naturals.map { UProduct($0) }).rawValue == naturals.reduce(1, *))
        #expect(mconcat(naturals.map { UMax($0) }).rawValue == naturals.max())
        #expect(mconcat(integers.map { SSum($0) }).rawValue == integers.reduce(0, +))
        #expect(mconcat(integers.map { SProduct($0) }).rawValue == integers.reduce(1, *))
    }

    @Test func agreesWithIntWhereItFits() {
        let small: [Int] = [-7, 3, 12, -1, 5, 9]
        #expect(mconcat(small.map { BigInt($0) }.map { SSum($0) }).rawValue == BigInt(mconcat(small.map { Int.Monoids.Sum($0) }).rawValue))
        #expect(mconcat(small.map { BigInt($0) }.map { SProduct($0) }).rawValue
            == BigInt(mconcat(small.map { Int.Monoids.Product($0) }).rawValue))
        let unsigned: [UInt64] = [7, 3, 12, 1, 5, 9]
        let viaUInt64 = mconcat(unsigned.map { UInt64.Monoids.Max($0) }).rawValue
        #expect(mconcat(unsigned.map { BigUInt($0) }.map { UMax($0) }).rawValue == BigUInt(viaUInt64))
    }

    @Test func productOfManyFactorsDoesNotOverflow() {
        let factorial30 = mconcat((1...30).map { UProduct(BigUInt($0)) }).rawValue
        #expect(factorial30.description == "265252859812191058636308480000000")
    }
}

/// Associativity and both identity laws, compared through the raw values.
private func isLawful<M: Monoid & RawRepresentable>(_ x: M, _ y: M, _ z: M) -> Bool where M.RawValue: Equatable {
    M.combine(M.combine(x, y), z).rawValue == M.combine(x, M.combine(y, z)).rawValue
        && M.combine(M.identity, x).rawValue == x.rawValue
        && M.combine(x, M.identity).rawValue == x.rawValue
}

/// Consecutive triples, for associativity.
private func triples<T>(_ values: [T]) -> [(T, T, T)] {
    zip(zip(values, values.dropFirst()), values.dropFirst(2)).map { ($0.0, $0.1, $1) }
}

@Suite struct BigIntRandomTests {
    @Test func staysInRangeAndCoversBothSigns() {
        var rng = SplitMix64(seed: 11)
        let draws = (0..<400).map { _ in BigInt.random(in: -5...5, using: &rng) }
        #expect(draws.allSatisfy { (-5...5).contains($0) })
        #expect(Set(draws).count == 11)
        let halfOpen = (0..<400).map { _ in BigInt.random(in: -3..<2, using: &rng) }
        #expect(Set(halfOpen) == Set([-3, -2, -1, 0, 1].map { BigInt($0) }))
        let unsigned = (0..<400).map { _ in BigUInt.random(in: 4..<7, using: &rng) }
        #expect(Set(unsigned) == Set([4, 5, 6].map { BigUInt($0) }))
    }

    @Test func emptyRangesGiveTheLowerBoundInsteadOfTrapping() {
        var rng = SplitMix64(seed: 12)
        #expect(BigInt.random(in: 4..<4, using: &rng) == 4)
        #expect(BigUInt.random(in: 9..<9, using: &rng) == 9)
    }

    @Test func singletonAndHugeRanges() {
        var rng = SplitMix64(seed: 13)
        #expect(BigInt.random(in: -9...(-9), using: &rng) == -9)
        let huge = BigInt(BigUInt(1) << 1_000)
        for _ in 0..<50 {
            #expect((-huge...huge).contains(BigInt.random(in: -huge...huge, using: &rng)))
        }
    }

    @Test func gensDrawWhatTheInjectedGeneratorDraws() {
        var viaGen = SplitMix64(seed: 21)
        var direct = SplitMix64(seed: 21)
        let bound = BigInt(BigUInt(10).power(30))
        let (closed, halfOpen) = (Gen<SplitMix64, BigInt>.bigInt(in: -bound...bound), Gen<SplitMix64, BigInt>.bigInt(in: -bound..<bound))
        for _ in 0..<50 {
            #expect(closed.runInPlace(&viaGen) == BigInt.random(in: -bound...bound, using: &direct))
            #expect(halfOpen.runInPlace(&viaGen) == BigInt.random(in: -bound..<bound, using: &direct))
            #expect(Gen<SplitMix64, BigUInt>.bigUInt(in: 3..<99).runInPlace(&viaGen) == BigUInt.random(in: 3..<99, using: &direct))
        }
    }
}
