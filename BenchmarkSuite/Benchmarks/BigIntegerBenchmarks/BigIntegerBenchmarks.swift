import Benchmark
import BigInteger
import Modular

// The SRP-6a hot paths at the RFC 5054 3072-bit group's size: `modPow` with a full-size and a
// 256-bit exponent, one multiplication, one reduction, one inverse, and decimal text both ways.
// Compare a change with `swift package benchmark --target BigIntegerBenchmarks baseline update <name>`
// before and after, then `baseline compare`.

func config() -> Benchmark.Configuration {
    Benchmark.Configuration(
        metrics: [.wallClock, .instructions, .mallocCountTotal],
        units: [.instructions: .count, .mallocCountTotal: .count],
        maxDuration: .seconds(2)
    )
}

/// A fixed generator, so every run measures the same operands.
struct SplitMix64: RandomNumberGenerator {
    var state: UInt64

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// RFC 5054 Appendix A, 3072-bit group.
let modulus = BigUInt(hex: """
    FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
    EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
    EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F\
    83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B\
    E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA0510\
    15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7\
    ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C\
    BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF
    """) ?? 0

let benchmarks: @Sendable () -> Void = {
    var generator = SplitMix64(state: 1)
    let fullExponent = BigUInt.random(below: modulus, using: &generator)
    let shortExponent = BigUInt.random(bitCount: 256, using: &generator)
    let lhs = BigUInt.random(below: modulus, using: &generator)
    let rhs = BigUInt.random(below: modulus, using: &generator)
    let product = lhs * rhs
    let text = lhs.description

    guard case let .success(context) = MontgomeryContext.make(modulus: modulus) else { return }

    Benchmark("modPow 3072-bit, 3072-bit exponent", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(context.power(5, fullExponent))
        }
    }
    Benchmark("modPow 3072-bit, 256-bit exponent", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(context.power(5, shortExponent))
        }
    }
    Benchmark("MontgomeryContext.make 3072-bit", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(MontgomeryContext.make(modulus: modulus))
        }
    }
    Benchmark("multiply 3072 × 3072 bits", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(lhs * rhs)
        }
    }
    Benchmark("remainder 6144 / 3072 bits", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(product % modulus)
        }
    }
    Benchmark("inverse mod 3072-bit prime", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(lhs.inverse(modulo: modulus))
        }
    }
    Benchmark("decimal text 3072 bits, both ways", configuration: config()) { benchmark in
        for _ in benchmark.scaledIterations {
            blackHole(BigUInt(text).map(\.description))
        }
    }
}
