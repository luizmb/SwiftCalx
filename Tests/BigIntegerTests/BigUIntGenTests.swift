// SPDX-License-Identifier: Apache-2.0

import BigInteger
import DataStructure
import Testing

@Suite struct BigUIntGenTests {
    @Test func gensDrawWhatTheInjectedGeneratorDraws() {
        let bound = BigUInt(10).power(40)
        let bits = Gen<SplitMix64, BigUInt>.bigUInt(bitCount: 300)
        let below = Gen<SplitMix64, BigUInt>.bigUInt(below: bound)
        let inRange = Gen<SplitMix64, BigUInt>.bigUInt(in: 5...9)
        var viaGen = SplitMix64(seed: 99)
        var direct = SplitMix64(seed: 99)
        for _ in 0..<50 {
            #expect(bits.runInPlace(&viaGen) == BigUInt.random(bitCount: 300, using: &direct))
            #expect(below.runInPlace(&viaGen) == BigUInt.random(below: bound, using: &direct))
            #expect(inRange.runInPlace(&viaGen) == BigUInt.random(in: 5...9, using: &direct))
        }
        var first = SplitMix64(seed: 5)
        var again = SplitMix64(seed: 5)
        #expect(Gen<SplitMix64, BigUInt>.bigUInt(bitCount: 256).array(ofCount: 4).runInPlace(&first)
            == Gen<SplitMix64, BigUInt>.bigUInt(bitCount: 256).array(ofCount: 4).runInPlace(&again))
    }
}
