// SPDX-License-Identifier: Apache-2.0

import BigInteger

/// An SRP-6a client exchange, as a chain of values: each step is a pure function from the
/// previous state and the server's message to the next state, or the reason to abort.
///
/// ```
/// SRPClient ──respond(salt:serverPublicKey:)──▶ SRPClientProof ──verify(serverProof:)──▶ SRPSession
///             (server's s, B)                   (send A, M1)        (server's M2)          (K)
/// ```
///
/// Nothing is random inside: the private value `a` is passed in, so the same inputs always give
/// the same messages. Draw `a` from a secure generator (32 bytes or more) for real use.
///
/// The big-integer arithmetic isn't constant-time; see the module's notes on timing.
public struct SRPClient: Sendable {
    /// Group, hash and encoding.
    public let configuration: SRPConfiguration
    /// `I`, the identity: `"Pair-Setup"` in HomeKit.
    public let username: [UInt8]
    /// `P`, the password: the setup code in HomeKit.
    public let password: [UInt8]
    /// `a`, the client's private value.
    public let privateKey: BigUInt
    /// `A = gᵃ mod N`.
    public let publicKey: BigUInt

    /// A client ready for the server's salt and public key. Fails if `a ≡ 0 (mod N)`.
    public static func make(
        configuration: SRPConfiguration,
        username: [UInt8],
        password: [UInt8],
        privateKey: BigUInt
    ) -> Result<SRPClient, SRPError> {
        guard !(privateKey % configuration.group.modulus).isZero else { return .failure(.invalidPrivateKey) }
        return SRP.power(privateKey, configuration).map {
            SRPClient(configuration: configuration, username: username, password: password, privateKey: privateKey, publicKey: $0)
        }
    }

    /// Answers the server's salt `s` and public value `B` with the client's `A` and proof `M1`.
    ///
    /// Aborts when `B` is longer than the modulus, when `B ≡ 0 (mod N)`, or when `u = 0`, as
    /// RFC 5054 requires.
    public func respond(salt: [UInt8], serverPublicKey: [UInt8]) -> Result<SRPClientProof, SRPError> {
        let group = configuration.group
        guard serverPublicKey.count <= group.byteCount else {
            return .failure(.invalidLength(.serverPublicKey, expected: group.byteCount, actual: serverPublicKey.count))
        }
        let serverKey = BigUInt(bigEndian: serverPublicKey)
        guard !(serverKey % group.modulus).isZero else { return .failure(.invalidServerPublicKey) }
        let scrambler = SRP.scrambler(clientPublicKey: publicKey, serverPublicKey: serverKey, configuration)
        guard !scrambler.isZero else { return .failure(.invalidScramblingParameter) }
        let passwordKey = SRP.passwordKey(salt: salt, username: username, password: password, configuration.hash)
        let secret = SRP.clientSecret(
            serverPublicKey: serverKey,
            privateKey: privateKey,
            passwordKey: passwordKey,
            scrambler: scrambler,
            configuration
        )
        return secret.map { proofs(sessionKey: SRP.sessionKey(secret: $0, configuration), salt: salt, serverPublicKey: serverKey) }
    }

    private func proofs(sessionKey: [UInt8], salt: [UInt8], serverPublicKey: BigUInt) -> SRPClientProof {
        let proof = SRP.clientProof(
            username: username,
            salt: salt,
            clientPublicKey: publicKey,
            serverPublicKey: serverPublicKey,
            sessionKey: sessionKey,
            configuration
        )
        let serverProof = SRP.serverProof(clientPublicKey: publicKey, clientProof: proof, sessionKey: sessionKey, configuration)
        return SRPClientProof(
            publicKey: Transcript.written(configuration.transcripts.padded, publicKey),
            proof: proof,
            expectedServerProof: serverProof,
            sessionKey: sessionKey
        )
    }
}

/// The client's message, and what it expects back.
public struct SRPClientProof: Sendable, Hashable {
    /// `PAD(A)`, to send.
    public let publicKey: [UInt8]
    /// `M1`, to send.
    public let proof: [UInt8]
    /// `M2` as the server must compute it.
    let expectedServerProof: [UInt8]
    /// `K`, released by ``verify(serverProof:)`` only once the server has proved itself.
    let sessionKey: [UInt8]

    /// Checks the server's proof `M2`; on a match, the session key is shared.
    public func verify(serverProof: [UInt8]) -> Result<SRPSession, SRPError> {
        guard serverProof.count == expectedServerProof.count else {
            return .failure(.invalidLength(.serverProof, expected: expectedServerProof.count, actual: serverProof.count))
        }
        return constantTimeEquals(serverProof, expectedServerProof)
            ? .success(SRPSession(sessionKey: sessionKey))
            : .failure(.serverProofMismatch)
    }
}

/// A verified SRP exchange: both sides hold `K`.
public struct SRPSession: Sendable, Hashable {
    /// `K = H(S)`, the shared session key. HomeKit feeds it to HKDF-SHA-512 for the next keys.
    public let sessionKey: [UInt8]
}

/// Compares every byte, whatever the first difference, so the time taken doesn't reveal where it is.
func constantTimeEquals(_ lhs: [UInt8], _ rhs: [UInt8]) -> Bool {
    lhs.count == rhs.count && zip(lhs, rhs).reduce(UInt8(0)) { $0 | ($1.0 ^ $1.1) } == 0
}
