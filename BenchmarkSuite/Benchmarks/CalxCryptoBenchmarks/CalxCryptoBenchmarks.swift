import Benchmark
import BigInteger
import CalxCrypto
import CalxCryptoLive

// One full SRP-6a client exchange with the HomeKit configuration (3072-bit group, SHA-512):
// build the client (A = gᵃ), answer the server's salt and B (two modPows: gˣ and the secret),
// then check M2. The server's side is computed once, outside the measurement.

let username = Array("Pair-Setup".utf8)
let password = Array("123-45-678".utf8)
let salt: [UInt8] = (0..<16).map { UInt8(truncatingIfNeeded: $0 &* 37 &+ 11) }
let configuration = SRPConfiguration.homeKit(sha512: .sha512)
let group = configuration.group
let clientPrivateKey = BigUInt(bigEndian: (0..<32).map { UInt8(truncatingIfNeeded: $0 &* 91 &+ 7) })
let serverPrivateKey = BigUInt(bigEndian: (0..<32).map { UInt8(truncatingIfNeeded: $0 &* 53 &+ 3) })
let passwordKey = SRP.passwordKey(salt: salt, username: username, password: password, Hash.sha512)
let verifier = (try? SRP.power(passwordKey, configuration).get()) ?? .zero
let serverPublicKey = (SRP.multiplier(configuration) * verifier + ((try? SRP.power(serverPrivateKey, configuration).get()) ?? .zero))
    % group.modulus
let serverProof: [UInt8] = {
    guard
        let client = try? SRPClient.make(configuration: configuration, username: username, password: password, privateKey: clientPrivateKey).get(),
        let proof = try? client.respond(salt: salt, serverPublicKey: serverPublicKey.bigEndianBytes).get()
    else { return [] }
    let scrambler = SRP.scrambler(clientPublicKey: client.publicKey, serverPublicKey: serverPublicKey, configuration)
    let base = client.publicKey * ((try? verifier.power(scrambler, modulo: group.modulus).get()) ?? .zero) % group.modulus
    let secret = (try? base.power(serverPrivateKey, modulo: group.modulus).get()) ?? .zero
    return SRP.serverProof(
        clientPublicKey: client.publicKey,
        clientProof: proof.proof,
        sessionKey: SRP.sessionKey(secret: secret, configuration),
        configuration
    )
}()

let benchmarks: @Sendable () -> Void = {
    let config = Benchmark.Configuration(
        metrics: [.wallClock, .instructions, .mallocCountTotal],
        units: [.instructions: .count, .mallocCountTotal: .count],
        maxDuration: .seconds(3)
    )

    Benchmark("SRP client exchange (HomeKit, 3072-bit, SHA-512)", configuration: config) { benchmark in
        for _ in benchmark.scaledIterations {
            let session = SRPClient.make(configuration: configuration, username: username, password: password, privateKey: clientPrivateKey)
                .flatMap { $0.respond(salt: salt, serverPublicKey: serverPublicKey.bigEndianBytes) }
                .flatMap { $0.verify(serverProof: serverProof) }
            blackHole(session)
        }
    }
}
