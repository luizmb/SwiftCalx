// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import DataStructure
import Modular

/// Why an SRP step has no answer.
public enum SRPError: Error, Sendable, Hashable {
    /// The group's modulus is below 3 or its generator isn't in `2 ..< N`.
    case invalidGroup
    /// The client's private value `a` is 0 mod N.
    case invalidPrivateKey
    /// The server's public value `B` is 0 mod N (RFC 5054 §2.6: the client must abort).
    case invalidServerPublicKey
    /// The scrambling parameter `u = H(PAD(A) ‖ PAD(B))` came out 0 (the client must abort).
    case invalidScramblingParameter
    /// A field had the wrong length.
    case invalidLength(SRPField, expected: Int, actual: Int)
    /// The server's proof `M2` didn't match: it doesn't know the verifier, or the transcript differs.
    case serverProofMismatch
    /// Modular arithmetic refused the group. Not expected with a valid group.
    case modular(ModularError)
}

/// A message field, for ``SRPError/invalidLength(_:expected:actual:)``.
public enum SRPField: Sendable, Hashable {
    /// `B`, at most the modulus's byte length.
    case serverPublicKey
    /// `M2`, one digest long.
    case serverProof
}

/// An SRP group: a safe prime `N` and a generator `g`.
public struct SRPGroup: Sendable, Hashable {
    /// `N`.
    public let modulus: BigUInt
    /// `g`.
    public let generator: BigUInt

    /// The modulus's length in bytes: what `PAD()` pads to.
    public var byteCount: Int { modulus.byteCount }

    /// A group from its modulus and generator, checking `N ≥ 3` and `1 < g < N`. Primality
    /// isn't checked here (a 3072-bit Miller–Rabin costs real time); `BigUInt.isProbablePrime(rounds:using:)` can.
    public static func make(modulus: BigUInt, generator: BigUInt) -> Result<SRPGroup, SRPError> {
        modulus >= 3 && generator > 1 && generator < modulus
            ? .success(SRPGroup(modulus: modulus, generator: generator))
            : .failure(.invalidGroup)
    }

    /// RFC 5054 Appendix A, 3072 bits, `g = 5`: HomeKit's and AirPlay 2's group.
    public static let rfc5054Group3072 = SRPGroup(modulus: BigUInt(hex: rfc5054Modulus3072) ?? .zero, generator: 5)

    /// RFC 5054 Appendix A, 1024 bits, `g = 2`: the group of RFC 5054's Appendix B test vectors.
    public static let rfc5054Group1024 = SRPGroup(modulus: BigUInt(hex: rfc5054Modulus1024) ?? .zero, generator: 2)
}

/// How the byte strings of `A`, `B` and `S` are written where implementations disagree.
///
/// Everyone agrees on `k = H(N ‖ PAD(g))` and `u = H(PAD(A) ‖ PAD(B))`. They differ on whether
/// leading zero bytes are kept in three places: `S` in `K = H(S)`, `A` and `B` in the client
/// proof `M1`, and `A` in the server proof `M2`. The variants agree whenever `A`, `B` and `S`
/// have no leading zero byte, so a mismatch shows up as pairing failing about 3 times in 256.
public struct SRPEncoding: Sendable, Hashable {
    /// Whether a value keeps its leading zero bytes (padded to the modulus's length) or drops them.
    public enum Width: Sendable, Hashable {
        /// Leading zero bytes dropped.
        case minimal
        /// Left-padded with zero bytes to the modulus's length.
        case padded
    }

    /// `S` in `K = H(S)`.
    public let sessionKeyInput: Width
    /// `A` and `B` in `M1`.
    public let clientProofPublicKeys: Width
    /// `A` in `M2`.
    public let serverProofPublicKey: Width

    /// Spells out a variant.
    public init(sessionKeyInput: Width, clientProofPublicKeys: Width, serverProofPublicKey: Width) {
        self.sessionKeyInput = sessionKeyInput
        self.clientProofPublicKeys = clientProofPublicKeys
        self.serverProofPublicKey = serverProofPublicKey
    }

    /// Apple's HomeKit ADK, which HomePods and Apple TVs run: `K = H(S)` without leading zeros,
    /// `M1` over `A` and `B` without leading zeros, `M2` over `A` padded. HAP-python accepts this
    /// variant first.
    public static let appleHomeKit = SRPEncoding(
        sessionKeyInput: .minimal,
        clientProofPublicKeys: .minimal,
        serverProofPublicKey: .padded
    )

    /// Everything padded to the modulus's length, as homebridge's fast-srp-hap and aiohomekit ≥ 4 send.
    public static let padded = SRPEncoding(sessionKeyInput: .padded, clientProofPublicKeys: .padded, serverProofPublicKey: .padded)
}

/// Everything an SRP exchange fixes in advance: the group, the hash and the encoding variant.
public struct SRPConfiguration: Sendable {
    /// `N` and `g`.
    public let group: SRPGroup
    /// Where leading zero bytes are kept.
    public let encoding: SRPEncoding
    /// `H`.
    public let hash: Hash
    /// The hash inputs this configuration fixes, built once here rather than on every exchange.
    let transcripts: SRPTranscripts

    /// Bundles a configuration.
    public init(group: SRPGroup, encoding: SRPEncoding, hash: Hash) {
        self.group = group
        self.encoding = encoding
        self.hash = hash
        transcripts = SRPTranscripts(group: group, encoding: encoding, hash: hash)
    }

    /// HomeKit / AirPlay 2 pair-setup: the 3072-bit group and Apple's encoding, with the SHA-512
    /// implementation you inject (`Hash.sha512` from `CalxCryptoLive`).
    public static func homeKit(sha512: Hash) -> SRPConfiguration {
        SRPConfiguration(group: .rfc5054Group3072, encoding: .appleHomeKit, hash: sha512)
    }
}

/// SRP-6a's formulas (RFC 5054 §2.5–2.6, with the HomeKit proofs), each a pure function.
///
/// ``SRPClient`` strings these together; they're public so a test server, or a protocol with
/// another message flow, can reuse the same math.
public enum SRP {
    /// `PAD(x)`: big-endian, left-padded with zero bytes to the modulus's length.
    public static func padded(_ value: BigUInt, in group: SRPGroup) -> [UInt8] {
        Transcript.written(Transcript.padded(in: group), value)
    }

    /// `value` written at `width`.
    public static func encoded(_ value: BigUInt, _ width: SRPEncoding.Width, in group: SRPGroup) -> [UInt8] {
        Transcript.written(Transcript.number(width, in: group), value)
    }

    /// `k = H(N ‖ PAD(g))`.
    public static func multiplier(_ configuration: SRPConfiguration) -> BigUInt {
        let group = configuration.group
        return hashed(Transcript.written(configuration.transcripts.multiplier, (group.modulus, group.generator)), configuration.hash)
    }

    /// `x = H(s ‖ H(I ‖ ":" ‖ P))`.
    public static func passwordKey(salt: [UInt8], username: [UInt8], password: [UInt8], _ hash: Hash) -> BigUInt {
        let identity = Transcript.bytes.product(.combine(Transcript.literal(":"), Transcript.bytes))
        let transcript = Transcript.bytes.product(Transcript.bytes.contramap(hash.digest))
        return hashed(Transcript.written(transcript, (salt, Transcript.written(identity, (username, password)))), hash)
    }

    /// `g^exponent mod N`: `A` from `a`, a verifier `v` from `x`.
    public static func power(_ exponent: BigUInt, _ configuration: SRPConfiguration) -> Result<BigUInt, SRPError> {
        configuration.group.generator.power(exponent, modulo: configuration.group.modulus).mapError(SRPError.modular)
    }

    /// `u = H(PAD(A) ‖ PAD(B))`.
    public static func scrambler(
        clientPublicKey: BigUInt,
        serverPublicKey: BigUInt,
        _ configuration: SRPConfiguration
    ) -> BigUInt {
        hashed(Transcript.written(configuration.transcripts.scrambler, (clientPublicKey, serverPublicKey)), configuration.hash)
    }

    /// The client's premaster secret `S = (B − k·gˣ)^(a + u·x) mod N`.
    public static func clientSecret(
        serverPublicKey: BigUInt,
        privateKey: BigUInt,
        passwordKey: BigUInt,
        scrambler: BigUInt,
        _ configuration: SRPConfiguration
    ) -> Result<BigUInt, SRPError> {
        let modulus = configuration.group.modulus
        return power(passwordKey, configuration).flatMap { verifier in
            let base = (serverPublicKey % modulus + modulus - multiplier(configuration) * verifier % modulus) % modulus
            return base.power(privateKey + scrambler * passwordKey, modulo: modulus).mapError(SRPError.modular)
        }
    }

    /// `K = H(S)`, `S` written as the encoding says.
    public static func sessionKey(secret: BigUInt, _ configuration: SRPConfiguration) -> [UInt8] {
        configuration.hash.digest(Transcript.written(configuration.transcripts.sessionKeyInput, secret))
    }

    /// The client's proof `M1 = H(H(N) ⊕ H(g) ‖ H(I) ‖ s ‖ A ‖ B ‖ K)`.
    public static func clientProof(
        username: [UInt8],
        salt: [UInt8],
        clientPublicKey: BigUInt,
        serverPublicKey: BigUInt,
        sessionKey: [UInt8],
        _ configuration: SRPConfiguration
    ) -> [UInt8] {
        let (group, hash) = (configuration.group, configuration.hash)
        let groupHash = zip(hash.digest(group.modulus.bigEndianBytes), hash.digest(group.generator.bigEndianBytes)).map { $0 ^ $1 }
        let fields = ClientProofFields(
            groupHash: groupHash,
            username: username,
            salt: salt,
            clientPublicKey: clientPublicKey,
            serverPublicKey: serverPublicKey,
            sessionKey: sessionKey
        )
        return hash.digest(Transcript.written(configuration.transcripts.clientProof, fields))
    }

    /// The server's proof `M2 = H(A ‖ M1 ‖ K)`.
    public static func serverProof(
        clientPublicKey: BigUInt,
        clientProof: [UInt8],
        sessionKey: [UInt8],
        _ configuration: SRPConfiguration
    ) -> [UInt8] {
        configuration.hash.digest(Transcript.written(configuration.transcripts.serverProof, (clientPublicKey, (clientProof, sessionKey))))
    }

    private static func hashed(_ bytes: [UInt8], _ hash: Hash) -> BigUInt {
        BigUInt(bigEndian: hash.digest(bytes))
    }
}

/// `M1`'s fields, in transcript order.
struct ClientProofFields: Sendable {
    let groupHash: [UInt8]
    let username: [UInt8]
    let salt: [UInt8]
    let clientPublicKey: BigUInt
    let serverPublicKey: BigUInt
    let sessionKey: [UInt8]
}

/// The printers for every hash input an ``SRPConfiguration`` fixes: its group decides the padding,
/// its encoding which fields are padded, its hash `H(I)` in `M1`.
struct SRPTranscripts: Sendable {
    /// `PAD()`.
    let padded: Transcript.Printer<BigUInt>
    /// `N ‖ PAD(g)`, for `k`.
    let multiplier: Transcript.Printer<(BigUInt, BigUInt)>
    /// `PAD(A) ‖ PAD(B)`, for `u`.
    let scrambler: Transcript.Printer<(BigUInt, BigUInt)>
    /// `S`, for `K`.
    let sessionKeyInput: Transcript.Printer<BigUInt>
    /// `H(N) ⊕ H(g) ‖ H(I) ‖ s ‖ A ‖ B ‖ K`, for `M1`.
    let clientProof: Transcript.Printer<ClientProofFields>
    /// `A ‖ M1 ‖ K`, for `M2`.
    let serverProof: Transcript.Printer<(BigUInt, ([UInt8], [UInt8]))>

    init(group: SRPGroup, encoding: SRPEncoding, hash: Hash) {
        let padded = Transcript.padded(in: group)
        let proofKey = Transcript.number(encoding.clientProofPublicKeys, in: group)
        self.padded = padded
        multiplier = Transcript.minimal.product(padded)
        scrambler = padded.product(padded)
        sessionKeyInput = Transcript.number(encoding.sessionKeyInput, in: group)
        clientProof = mconcat([
            Transcript.bytes.contramap { (fields: ClientProofFields) in fields.groupHash },
            Transcript.bytes.contramap { hash.digest($0.username) },
            Transcript.bytes.contramap(\.salt),
            proofKey.contramap(\.clientPublicKey),
            proofKey.contramap(\.serverPublicKey),
            Transcript.bytes.contramap(\.sessionKey)
        ])
        serverProof = Transcript.number(encoding.serverProofPublicKey, in: group).product(Transcript.bytes.product(Transcript.bytes))
    }
}

/// SRP's hash inputs as FP classic printers: `ClassicPrinter<[UInt8], Never, A>`, seen as the
/// `Convert` from a value to the in-place append that writes it (`printer.classic`). `product`
/// prints a pair, each half with its own printer; `combine` (`<>`) and `mconcat` print one value with
/// several printers in turn; `contramap` picks what to print. A transcript is written into one
/// buffer, once, where `+` built a new array per field. Each print still allocates one small
/// closure context per field and per join (about 50 per exchange); FP#146 tracks removing that.
enum Transcript {
    /// Writes an `A` into a byte transcript; never fails.
    typealias Printer<A> = Convert<A, EndoMut<[UInt8]>, Never>

    /// The bytes as they are.
    static let bytes = Printer<[UInt8]> { bytes in .success(EndoMut { $0.append(contentsOf: bytes) }) }

    /// A number with its leading zero bytes dropped.
    static let minimal: Printer<BigUInt> = bytes.contramap(get(\.bigEndianBytes))

    /// `PAD()`: the zero bytes that bring a number up to the modulus's length, then the number.
    static func padded(in group: SRPGroup) -> Printer<BigUInt> {
        Printer.combine(zeros(upTo: group.byteCount), bytes).contramap(get(\.bigEndianBytes))
    }

    /// A number at `width`.
    static func number(_ width: SRPEncoding.Width, in group: SRPGroup) -> Printer<BigUInt> {
        switch width {
        case .minimal: minimal
        case .padded: padded(in: group)
        }
    }

    /// Fixed text, whatever the value.
    static func literal<A>(_ text: String) -> Printer<A> {
        Printer { _ in .success(EndoMut { $0.append(contentsOf: text.utf8) }) }
    }

    /// The zero bytes that would bring the printed bytes up to `count`: nothing when they're
    /// already that long or longer.
    static func zeros(upTo count: Int) -> Printer<[UInt8]> {
        Printer { bytes in .success(EndoMut { $0.append(contentsOf: repeatElement(0, count: Swift.max(count - bytes.count, 0))) }) }
    }

    /// Runs a printer into a fresh transcript.
    static func written<A: Sendable>(_ printer: Printer<A>, _ value: A) -> [UInt8] {
        ClassicPrinter<[UInt8], Never, A>(printer).run(value, appendingTo: []).output
    }
}

private let rfc5054Modulus3072 = """
FFFFFFFFFFFFFFFFC90FDAA22168C234C4C6628B80DC1CD129024E088A67CC74020BBEA63B139B22514A08798E3404DD\
EF9519B3CD3A431B302B0A6DF25F14374FE1356D6D51C245E485B576625E7EC6F44C42E9A637ED6B0BFF5CB6F406B7ED\
EE386BFB5A899FA5AE9F24117C4B1FE649286651ECE45B3DC2007CB8A163BF0598DA48361C55D39A69163FA8FD24CF5F\
83655D23DCA3AD961C62F356208552BB9ED529077096966D670C354E4ABC9804F1746C08CA18217C32905E462E36CE3B\
E39E772C180E86039B2783A2EC07A28FB5C55DF06F4C52C9DE2BCBF6955817183995497CEA956AE515D2261898FA0510\
15728E5A8AAAC42DAD33170D04507A33A85521ABDF1CBA64ECFB850458DBEF0A8AEA71575D060C7DB3970F85A6E1E4C7\
ABF5AE8CDB0933D71E8C94E04A25619DCEE3D2261AD2EE6BF12FFA06D98A0864D87602733EC86A64521F2B18177B200C\
BBE117577A615D6C770988C0BAD946E208E24FA074E5AB3143DB5BFCE0FD108E4B82D120A93AD2CAFFFFFFFFFFFFFFFF
"""

private let rfc5054Modulus1024 = """
EEAF0AB9ADB38DD69C33F80AFA8FC5E86072618775FF3C0B9EA2314C9C256576D674DF7496EA81D3383B4813D692C6E0\
E0D5D8E250B98BE48E495C1D6089DAD15DC7D7B46154D6B6CE8EF4AD69B15D4982559B297BCF1885C529F566660E57EC\
68EDBC3C05726CC02FD4CBF4976EAA9AFD5138FE8376435B9FC61D2FC0EB06E3
"""
