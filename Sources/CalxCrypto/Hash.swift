// SPDX-License-Identifier: Apache-2.0

/// A hash function as a value: its digest length, and the digest of a sequence of chunks.
///
/// SRP and HKDF take one, so neither is tied to an implementation. `CalxCryptoLive` has the
/// swift-crypto ones (`Hash.sha512`, …).
///
/// Byte arrays already form a monoid (FP's `Array`: `<>` concatenates), and hashing the
/// concatenation is what ``digest(chunks:)`` computes. A running hash state isn't a monoid (two
/// partial states can't be combined, only extended), so implementations fold chunks into it.
public struct Hash: Sendable {
    /// The digest length in bytes.
    public let byteCount: Int
    private let fold: @Sendable (AnySequence<[UInt8]>) -> [UInt8]

    /// A hash from its digest length and its digest of `chunk₁ ‖ chunk₂ ‖ …`, which should fold
    /// the chunks one at a time rather than join them.
    public init(byteCount: Int, digestOfChunks: @escaping @Sendable (AnySequence<[UInt8]>) -> [UInt8]) {
        self.byteCount = byteCount
        fold = digestOfChunks
    }

    /// `H(bytes)`.
    public func digest(_ bytes: [UInt8]) -> [UInt8] {
        fold(AnySequence(CollectionOfOne(bytes)))
    }

    /// `H(chunk₁ ‖ chunk₂ ‖ …)`, so a long stream never has to be in memory at once.
    public func digest(chunks: some Sequence<[UInt8]>) -> [UInt8] {
        fold(AnySequence(chunks))
    }
}
