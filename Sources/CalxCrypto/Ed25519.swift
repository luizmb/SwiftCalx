// SPDX-License-Identifier: Apache-2.0

import DataStructure

/// Why a signature operation has no answer.
public enum SignatureError: Error, Sendable, Hashable {
    /// Ed25519 seeds and public keys are 32 bytes.
    case invalidKeySize(Int)
    /// The implementation refused to sign or derive with a well-sized key.
    case signingFailed
    /// The signature doesn't verify for this message and key.
    case invalidSignature
}

/// An Ed25519 private key: its 32-byte seed (RFC 8032's private key). The seed is the secret.
public struct Ed25519SigningKey: Sendable, Hashable {
    /// The 32 seed bytes.
    public let seed: [UInt8]

    /// Checks the size. The public key comes from an ``Ed25519`` implementation:
    /// ``Ed25519/verifyingKey(for:)``.
    public static func make(seed: [UInt8]) -> Result<Ed25519SigningKey, SignatureError> {
        seed.count == 32 ? .success(Ed25519SigningKey(seed: seed)) : .failure(.invalidKeySize(seed.count))
    }
}

/// An Ed25519 public key.
public struct Ed25519VerifyingKey: Sendable, Hashable {
    /// The 32 key bytes.
    public let bytes: [UInt8]

    /// Checks the size. Bytes that aren't a curve point simply never verify.
    public static func make(_ bytes: [UInt8]) -> Result<Ed25519VerifyingKey, SignatureError> {
        bytes.count == 32 ? .success(Ed25519VerifyingKey(bytes: bytes)) : .failure(.invalidKeySize(bytes.count))
    }
}

/// Ed25519 signatures (RFC 8032) as a dependency: a protocol witness, injected like a location
/// service rather than called as a global.
///
/// Signing isn't a pure function everywhere. On Apple platforms swift-crypto signs through
/// CryptoKit, which mixes its own randomness into every signature and takes no generator to draw
/// it from; elsewhere signatures are RFC 8032's deterministic ones. So the library never signs by
/// itself: code takes an `Ed25519` (directly, or from a `Reader`), the program's edge builds the
/// live one with `Ed25519()` from `CalxCryptoLive`, and tests pass their own with
/// ``init(verifyingKey:sign:isValid:)``.
///
/// ```swift
/// struct World { let ed25519: Ed25519 }
/// let world = World(ed25519: Ed25519())                        // CalxCryptoLive; the only live instance
///
/// let proof = Ed25519.signing(message, with: key)             // ReaderTResult<Ed25519, SignatureError, [UInt8]>
/// proof.run(world.ed25519)                                   // Result<[UInt8], SignatureError>
/// ```
///
/// Whatever the implementation, don't compare signatures for equality: verify them.
public struct Ed25519: Sendable {
    /// The signature length.
    public static let signatureByteCount = 64

    private let deriveVerifyingKey: @Sendable (Ed25519SigningKey) -> Result<Ed25519VerifyingKey, SignatureError>
    private let signMessage: @Sendable ([UInt8], Ed25519SigningKey) -> Result<[UInt8], SignatureError>
    private let checkSignature: @Sendable ([UInt8], [UInt8], Ed25519VerifyingKey) -> Bool

    /// An implementation from its three operations: the public key for a private key, a
    /// signature of a message, and whether a signature (first) is valid for a message
    /// (second) and key.
    public init(
        verifyingKey: @escaping @Sendable (Ed25519SigningKey) -> Result<Ed25519VerifyingKey, SignatureError>,
        sign: @escaping @Sendable (_ message: [UInt8], _ key: Ed25519SigningKey) -> Result<[UInt8], SignatureError>,
        isValid: @escaping @Sendable (_ signature: [UInt8], _ message: [UInt8], _ key: Ed25519VerifyingKey) -> Bool
    ) {
        deriveVerifyingKey = verifyingKey
        signMessage = sign
        checkSignature = isValid
    }

    /// The public key for `key`.
    public func verifyingKey(for key: Ed25519SigningKey) -> Result<Ed25519VerifyingKey, SignatureError> {
        deriveVerifyingKey(key)
    }

    /// `key`'s signature of `message`.
    public func sign(_ message: [UInt8], with key: Ed25519SigningKey) -> Result<[UInt8], SignatureError> {
        signMessage(message, key)
    }

    /// Whether `signature` is `key`'s signature of `message`.
    public func isValid(_ signature: [UInt8], for message: [UInt8], with key: Ed25519VerifyingKey) -> Bool {
        checkSignature(signature, message, key)
    }

    /// The message back when the signature checks out, so verification sits in a Kleisli
    /// pipeline: verify, then decode what was signed.
    public func verify(_ signature: [UInt8], for message: [UInt8], with key: Ed25519VerifyingKey) -> Result<[UInt8], SignatureError> {
        isValid(signature, for: message, with: key) ? .success(message) : .failure(.invalidSignature)
    }
}

public extension Ed25519 {
    /// Signing, with the implementation read from the environment. The forms here are
    /// `ReaderTResult`s: chain them with `flatMap` (or `>>-`), stopping at the first failure,
    /// and run the whole chain once with the implementation.
    static func signing(_ message: [UInt8], with key: Ed25519SigningKey) -> ReaderTResult<Ed25519, SignatureError, [UInt8]> {
        ReaderTResult { $0.sign(message, with: key) }
    }

    /// Verification, with the implementation read from the environment.
    static func verifying(
        _ signature: [UInt8],
        for message: [UInt8],
        with key: Ed25519VerifyingKey
    ) -> ReaderTResult<Ed25519, SignatureError, [UInt8]> {
        ReaderTResult { $0.verify(signature, for: message, with: key) }
    }

    /// The public key, with the implementation read from the environment.
    static func derivingVerifyingKey(for key: Ed25519SigningKey) -> ReaderTResult<Ed25519, SignatureError, Ed25519VerifyingKey> {
        ReaderTResult { $0.verifyingKey(for: key) }
    }
}
