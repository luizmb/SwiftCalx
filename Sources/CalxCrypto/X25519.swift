// SPDX-License-Identifier: Apache-2.0

import DataStructure

/// Why a key agreement has no answer.
public enum KeyAgreementError: Error, Sendable, Hashable {
    /// X25519 private and public keys are 32 bytes.
    case invalidKeySize(Int)
    /// The peer's key gives no shared secret (a low-order point yields all zeros, which
    /// implementations reject).
    case invalidPublicKey
    /// The implementation refused a well-sized private key.
    case invalidPrivateKey
}

/// An X25519 private key: 32 secret bytes.
public struct X25519PrivateKey: Sendable, Hashable {
    /// The 32 secret bytes.
    public let bytes: [UInt8]

    /// Checks the size. The public key comes from an ``X25519`` implementation:
    /// ``X25519/publicKey(for:)``.
    public static func make(_ bytes: [UInt8]) -> Result<X25519PrivateKey, KeyAgreementError> {
        bytes.count == 32 ? .success(X25519PrivateKey(bytes: bytes)) : .failure(.invalidKeySize(bytes.count))
    }
}

/// X25519 Diffie–Hellman (RFC 7748) as a protocol witness. Build the live one (`X25519()` from
/// `CalxCryptoLive`) where side effects live, and inject it.
public struct X25519: Sendable {
    private let derivePublicKey: @Sendable (X25519PrivateKey) -> Result<[UInt8], KeyAgreementError>
    private let agree: @Sendable (X25519PrivateKey, [UInt8]) -> Result<[UInt8], KeyAgreementError>

    /// An implementation from its two operations: the public key for a private key, and the
    /// shared secret with a peer's 32-byte public key.
    public init(
        publicKey: @escaping @Sendable (X25519PrivateKey) -> Result<[UInt8], KeyAgreementError>,
        sharedSecret: @escaping @Sendable (X25519PrivateKey, _ peerPublicKey: [UInt8]) -> Result<[UInt8], KeyAgreementError>
    ) {
        derivePublicKey = publicKey
        agree = sharedSecret
    }

    /// The 32-byte public key to send to the peer.
    public func publicKey(for privateKey: X25519PrivateKey) -> Result<[UInt8], KeyAgreementError> {
        derivePublicKey(privateKey)
    }

    /// The raw shared secret with `peerPublicKey`. Feed it to a key derivation; never use it as a key directly.
    public func sharedSecret(_ privateKey: X25519PrivateKey, peerPublicKey: [UInt8]) -> Result<[UInt8], KeyAgreementError> {
        peerPublicKey.count == 32 ? agree(privateKey, peerPublicKey) : .failure(.invalidKeySize(peerPublicKey.count))
    }

    /// The shared secret with the private key read from the environment.
    public func sharedSecret(with peerPublicKey: [UInt8]) -> ReaderTResult<X25519PrivateKey, KeyAgreementError, [UInt8]> {
        ReaderTResult { [self] in sharedSecret($0, peerPublicKey: peerPublicKey) }
    }
}
