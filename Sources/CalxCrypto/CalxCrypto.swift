// SPDX-License-Identifier: Apache-2.0

// CalxCrypto is a contract: every primitive is a protocol witness, a struct of its operations, so
// code here and in apps never calls a cryptography library directly. Live implementations over
// swift-crypto are in `CalxCryptoLive`, behind the `CalxCryptoLive` trait, built once where the
// program keeps its side effects (`World`). Tests inject their own.

/// One failure type for pipelines that cross areas (derive a key, then seal with it), so
/// Kleisli arrows from different areas compose with `>=>` after a `mapError`.
public enum CalxCryptoError: Error, Sendable, Hashable {
    /// From ``KeyDerivation``.
    case keyDerivation(KeyDerivationError)
    /// From ``ChaCha20Poly1305`` and its keys and nonces.
    case aead(AEADError)
    /// From ``Ed25519``.
    case signature(SignatureError)
    /// From ``X25519``.
    case keyAgreement(KeyAgreementError)
    /// From ``SRP``.
    case srp(SRPError)
}
