// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import DataStructure
import IntegerNumber
import Modular
import Testing

/// RFC 5054 Appendix A, the 3072-bit group (the RFC 3526 MODP prime), generator 5:
/// the group HomeKit and AirPlay 2 pairing use for SRP-6a.
enum RFC5054 {
    static let modulus = hex("""
    FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
    EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
    EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F\
    83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B\
    E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA0510\
    15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7\
    ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C\
    BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF
    """)
    static let generator: BigUInt = 5

    static func context() -> MontgomeryContext? {
        try? MontgomeryContext.make(modulus: modulus).get()
    }
}

func hex(_ text: String, sourceLocation: SourceLocation = #_sourceLocation) -> BigUInt {
    guard let value = BigUInt(hex: text) else {
        Issue.record("Not hex: \(text)", sourceLocation: sourceLocation)
        return 0
    }
    return value
}

@Suite struct ModPowTests {
    @Test func matchesNaiveExponentiationForSmallValues() {
        var generator = SplitMix64(seed: 30)
        for _ in 0..<500 {
            let modulus = UInt64.random(in: 1...60_000, using: &generator)
            let base = UInt64.random(in: 0...100_000, using: &generator)
            let exponent = UInt64.random(in: 0...300, using: &generator)
            let expected = (0..<exponent).reduce(1 % modulus) { result, _ in result * (base % modulus) % modulus }
            #expect(BigUInt(base).power(BigUInt(exponent), modulo: BigUInt(modulus)) == .success(BigUInt(expected)))
        }
    }

    @Test func fermatOnTheSRPGroup() throws {
        let context = try #require(RFC5054.context())
        let n = RFC5054.modulus
        #expect(context.power(RFC5054.generator, n - 1) == 1)
        // A safe prime, and 5 is a quadratic non-residue: 5^((N−1)/2) ≡ −1.
        #expect(context.power(RFC5054.generator, (n - 1) >> 1) == n - 1)
    }

    @Test func knownVectorOnTheSRPGroup() throws {
        let context = try #require(RFC5054.context())
        let secret = hex(String(repeating: "ab", count: 192))
        // Python: format(pow(5, int("ab" * 192, 16), N), "x")
        let expected = hex("""
        58a45884e74c8a951628a7660a79988687849a90ab9a6728f208834a205e0a3eef0dc2851536d3e14bbf487334718882a4cbd387c8a711b5\
        74b3320cf3f8f387a1974a45c77373d3c88c4b434d823e57b2aa2634581e46afeef84ab4277a6645a8a682c6d9373048e855cfa78e444323\
        e93995d97bf2ecfbfdda163b873c574253ebfb423eb0e6d7c25ac498894637a547e2a52958dfcdeedcc9eb59a53547b0e9ff25f518488140\
        75e01706814c1c325a4dd28fc7bbe6e36179aab9d46ca77e37fc78e1893ef5af9f9a0c8eaa08caed09849749e8936dae772e6c03d6110709\
        cce18218ef08345aa51e239753eed02bf2ce15010d8127bddacc08cb746deafe8ee41d575208707c9685b84c20c35c48cc1e668892a12cf3\
        dc7d6519105b0f46a1988827a65761354cc167ca7d6f2f102020089d50a6547c3cc7405172b16c83b457578f0e55fea9beb9af309fca9c94\
        b4c13ad869224ef433714922f5409d764f1cd08a5ee0919620c28c298b7ef27ff0f3593fe712574107e0d426220268be
        """)
        #expect(context.power(RFC5054.generator, secret) == expected)
        #expect(RFC5054.generator.modPow(secret).runReader(context) == expected)
        #expect(RFC5054.generator.power(secret, modulo: RFC5054.modulus) == .success(expected))
    }

    @Test func mersenne521() {
        let modulus = BigUInt(1) << 521 - 1
        // Python: format(pow(3, 2**200 + 7, 2**521 - 1), "x")
        let expected = hex("""
        b07d35a767aed570f8b1ba2925f3d0bae7ddd1fabcbf8ebabf4b20778e0009c340c079a42e851f2f937d430fe7d18d1600c6f08e2d2c1ddb\
        b6457eaa4a92535a54
        """)
        #expect(BigUInt(3).power(BigUInt(1) << 200 + 7, modulo: modulus) == .success(expected))
    }

    @Test func evenModulusFallsBackToDivision() throws {
        // Python: pow(123456789123456789, 987654321987654321, 2**130)
        let expected = try #require(BigUInt("749383768875382651014282268412656873557"))
        #expect(BigUInt(123_456_789_123_456_789).power(987_654_321_987_654_321, modulo: BigUInt(1) << 130) == .success(expected))
    }

    @Test func degenerateModuli() {
        #expect(BigUInt(5).power(3, modulo: 0) == .failure(.zeroModulus))
        #expect(BigUInt(5).power(3, modulo: 1) == .success(0))
        #expect(BigUInt(5).power(0, modulo: 7) == .success(1))
        #expect(BigUInt(0).power(0, modulo: 7) == .success(1))
        #expect(MontgomeryContext.make(modulus: 10).map(\.modulus) == .failure(.evenModulus))
        #expect(MontgomeryContext.make(modulus: 0).map(\.modulus) == .failure(.zeroModulus))
    }
}

@Suite struct InverseTests {
    @Test func smallInverses() {
        #expect(BigUInt(3).inverse(modulo: 11) == .success(4))
        #expect(BigUInt(6).inverse(modulo: 9) == .failure(.notInvertible))
        #expect(BigUInt(0).inverse(modulo: 7) == .failure(.notInvertible))
        #expect(BigUInt(5).inverse(modulo: 0) == .failure(.zeroModulus))
    }

    /// Odd moduli take the binary algorithm, even ones extended Euclid: both against brute force.
    @Test func matchesBruteForceOnSmallModuli() {
        var generator = SplitMix64(seed: 36)
        for _ in 0..<400 {
            let modulus = Int.random(in: 2...1_500, using: &generator)
            let value = Int.random(in: 0...5_000, using: &generator)
            let expected = (0..<modulus).first { value * $0 % modulus == 1 }
            let result = BigUInt(value).inverse(modulo: BigUInt(modulus))
            #expect(result == (expected.map { .success(BigUInt($0)) } ?? .failure(.notInvertible)), "\(value)⁻¹ mod \(modulus)")
        }
    }

    @Test func multiWordOddModuli() {
        var generator = SplitMix64(seed: 37)
        for _ in 0..<100 {
            let modulus = BigUInt.random(bitCount: 64 * Int.random(in: 1...8, using: &generator), using: &generator) | 1
            guard modulus > 1 else { continue }
            let value = BigUInt.random(below: modulus, using: &generator)
            switch value.inverse(modulo: modulus) {
            case let .success(inverse):
                #expect(inverse < modulus)
                #expect(value * inverse % modulus == 1)
            case .failure:
                #expect(value.gcd(modulus) != 1)
            }
            // A planted common factor: never invertible.
            let factor = BigUInt.random(in: 3...1_000, using: &generator) | 1
            #expect((value * factor).inverse(modulo: modulus * factor) == .failure(.notInvertible))
        }
    }

    @Test func knownInverseOnTheSRPGroup() {
        // Python: format(pow(0x1234567890abcdef1234567890abcdef, -1, N), "x")
        let expected = hex("""
        4644c4c5fb2abd6dd3cadf0c00ff00d0ff4a0d7eed9c5a95784d817c7d5e7a7ac1993e1e2dc9565fa20ef9006f1f1cc1c2d26f07ea696481\
        9c256ec86c4711493f5e67157d799e83fc62a9b4f67b730b597b587c4ff17126b69ccd71e3b0250608d9502710c7cdf3de8e21e4f86f0aad\
        bb37abc1d4a5bc7f94bef78931bba347b6aa02909e33ecbb9619f9ee6fc6b8696165a45cee59079c6ad57313f698ccaf3a2564eea0270dc8\
        a3fb520e83f61de01832bde48ad3951d1925aeed2d8dd20ad72d9e8eaed1e896cf307a26574302ed1f73c9eb574a8c2bdf130e9549025ed3\
        b957120a652f0a609e87e452f65e864d9281be7c4f8897ed146ca74a9d98b083f91ce5bbef67ad25c5b76f4c653a2dd2b1881ca97f77a6d8\
        a33373e52d692e67487a425f5873a934e6533407eaae34914af9c8e1c384ec0c0ba0117c3b70f167a82e246e7e6368b96bbf98f96aba3b0d\
        e9b8bdbafb897d1632d7c1e65039893c25038b75ef1d68f3796b599bd2d6b45ffce6a59cfca818624f2a920baab071df
        """)
        #expect(hex("1234567890abcdef1234567890abcdef").inverse(modulo: RFC5054.modulus) == .success(expected))
    }

    @Test func inverseTimesValueIsOne() throws {
        let context = try #require(RFC5054.context())
        var generator = SplitMix64(seed: 31)
        for _ in 0..<20 {
            let value = BigUInt.random(in: 1...RFC5054.modulus - 1, using: &generator)
            let residue = context.residue(value)
            let inverse = try context.inverse(residue).get()
            #expect(context.multiply(residue, inverse) == context.one)
        }
    }
}

@Suite struct ResidueTests {
    @Test func arithmeticMatchesPlainModularArithmetic() throws {
        let modulus: BigUInt = 1_000_000_007
        let context = try MontgomeryContext.make(modulus: modulus).get()
        var generator = SplitMix64(seed: 32)
        for _ in 0..<500 {
            let a = BigUInt.random(bitCount: 80, using: &generator)
            let b = BigUInt.random(bitCount: 80, using: &generator)
            let (ra, rb) = (context.residue(a), context.residue(b))
            #expect(context.value(of: ra) == a % modulus)
            #expect(context.value(of: context.add(ra, rb)) == (a + b) % modulus)
            #expect(context.value(of: context.subtract(ra, rb)) == (a % modulus + modulus - b % modulus) % modulus)
            #expect(context.value(of: context.negate(ra)) == (modulus - a % modulus) % modulus)
            #expect(context.value(of: context.multiply(ra, rb)) == a * b % modulus)
        }
    }

    @Test func readersComposeWithTheModulusInjectedOnce() throws {
        let context = try MontgomeryContext.make(modulus: 23).get()
        // (5³ · 5⁻¹) mod 23 = 5² = 2
        let program = Residue.lift(5)
            .flatMap { base in Residue.power(base, 3).flatMap { cube in Residue.inverse(base).map { (cube, $0) } } }
            .flatMap { cube, inverse in
                switch inverse {
                case let .success(inverse): Residue.multiply(cube, inverse).flatMap(Residue.value)
                case .failure: Reader { _ in 0 }
                }
            }
        #expect(program.runReader(context) == 2)
    }

    @Test func sumAndProductAreMonoids() throws {
        let context = try #require(RFC5054.context())
        var generator = SplitMix64(seed: 33)
        let values = (0..<6).map { _ in BigUInt.random(below: RFC5054.modulus, using: &generator) }
        let sums = values.map { Residue.Sum(Residue.lift($0)) }
        let products = values.map { Residue.Product(Residue.lift($0)) }
        func run(_ sum: Residue.Sum) -> BigUInt { context.value(of: sum.reader.runReader(context)) }
        func run(_ product: Residue.Product) -> BigUInt { context.value(of: product.reader.runReader(context)) }

        #expect(run(.combine(.combine(sums[0], sums[1]), sums[2])) == run(.combine(sums[0], .combine(sums[1], sums[2]))))
        #expect(run(.combine(sums[0], .identity)) == run(sums[0]))
        #expect(run(.combine(.identity, sums[0])) == run(sums[0]))
        #expect(run(mconcat(sums)) == values.reduce(0, +) % RFC5054.modulus)

        let leftNested = Residue.Product.combine(.combine(products[0], products[1]), products[2])
        let rightNested = Residue.Product.combine(products[0], .combine(products[1], products[2]))
        #expect(run(leftNested) == run(rightNested))
        #expect(run(.combine(products[0], .identity)) == run(products[0]))
        #expect(run(.combine(.identity, products[0])) == run(products[0]))
        #expect(run(mconcat(products)) == values.reduce(1) { $0 * $1 % RFC5054.modulus })
    }
}

@Suite struct PrimalityTests {
    @Test func smallNumbers() {
        let primes: Set<Int> = [2, 3, 5, 7, 11, 13, 17, 19, 23, 29, 31, 37, 41, 43, 47, 53, 59, 61, 67, 71, 73, 79, 83, 89, 97]
        for value in 0..<100 {
            #expect(BigUInt(value).isProbablePrime(witnesses: BigUInt.firstTwelvePrimes) == primes.contains(value))
        }
        var generator = SplitMix64(seed: 34)
        #expect(BigUInt(4).isProbablePrime(rounds: 5, using: &generator) == false)
        #expect(BigUInt(3).isProbablePrime(rounds: 5, using: &generator))
    }

    @Test func primalityAsGen() {
        var generator = SplitMix64(seed: 35)
        let mersenne127 = (BigUInt(1) << 127) - 1
        #expect(mersenne127.isProbablePrime(rounds: 20).run(&generator))
        #expect(!(mersenne127 * 3).isProbablePrime(rounds: 20).run(&generator))
        #expect(!BigUInt(561).isProbablePrime(rounds: 20).run(&generator))
    }

    @Test func carmichaelNumbersAreComposite() {
        for carmichael: BigUInt in [561, 41_041, 825_265, 321_197_185, 3_215_031_751] {
            #expect(!carmichael.isProbablePrime(witnesses: BigUInt.firstTwelvePrimes))
        }
    }

    @Test func strongPseudoprimeToTheFirstPrimes() {
        // 3825123056546413051 is a strong pseudoprime to bases 2…23 but not to 29, 31 or 37.
        let value: BigUInt = 3_825_123_056_546_413_051
        #expect(value.isProbablePrime(witnesses: [2, 3, 5, 7, 11, 13, 17, 19, 23]))
        #expect(!value.isProbablePrime(witnesses: BigUInt.firstTwelvePrimes))
    }

    @Test func largePrimesAndComposites() {
        var generator = SplitMix64(seed: 35)
        #expect((BigUInt(1) << 127 - 1).isProbablePrime(rounds: 20, using: &generator))
        #expect((BigUInt(1) << 521 - 1).isProbablePrime(rounds: 10, using: &generator))
        #expect(!(BigUInt(1) << 128 + 1).isProbablePrime(rounds: 20, using: &generator))
        // One round each: a 3072-bit modPow is ~4 s in a debug build. N·3 fails trial division.
        #expect(RFC5054.modulus.isProbablePrime(rounds: 1, using: &generator))
        #expect((RFC5054.modulus >> 1).isProbablePrime(rounds: 1, using: &generator))
        #expect(!(RFC5054.modulus * 3).isProbablePrime(rounds: 1, using: &generator))
    }
}
