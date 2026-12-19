// SPDX-License-Identifier: Apache-2.0

import DataStructure

/// Why an authenticated encryption has no answer.
public enum AEADError: Error, Sendable, Hashable {
    /// Keys are 32 bytes.
    case invalidKeySize(Int)
    /// Nonces are 12 bytes.
    case invalidNonceSize(Int)
    /// A nonce label must be ASCII.
    case nonASCIILabel
    /// A sealed message is at least the 16-byte tag; this one had this many bytes.
    case truncated(Int)
    /// The tag didn't match: wrong key, wrong nonce, wrong associated data, or tampering.
    case authenticationFailure
    /// The implementation refused to seal well-sized input.
    case sealFailed
}

/// A 256-bit ChaCha20-Poly1305 key.
public struct AEADKey: Sendable, Hashable {
    /// The 32 key bytes.
    public let bytes: [UInt8]

    /// Validates the size.
    public static func make(_ bytes: [UInt8]) -> Result<AEADKey, AEADError> {
        bytes.count == 32 ? .success(AEADKey(bytes: bytes)) : .failure(.invalidKeySize(bytes.count))
    }
}

/// A 96-bit ChaCha20-Poly1305 nonce, with the two layouts HomeKit and AirPlay use.
public struct AEADNonce: Sendable, Hashable {
    /// The 12 nonce bytes.
    public let bytes: [UInt8]

    /// Validates the size.
    public static func make(_ bytes: [UInt8]) -> Result<AEADNonce, AEADError> {
        bytes.count == 12 ? .success(AEADNonce(bytes: bytes)) : .failure(.invalidNonceSize(bytes.count))
    }

    /// Four zero bytes, then `value` as 8 little-endian bytes: the per-frame counter nonce.
    ///
    /// ```swift
    /// AEADNonce.counter(1).bytes   // [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0]
    /// ```
    public static func counter(_ value: UInt64) -> AEADNonce {
        AEADNonce(bytes: [0, 0, 0, 0] + (0..<8).map { UInt8(truncatingIfNeeded: value >> (8 * $0)) })
    }

    /// An ASCII label left-padded with zero bytes to 12: pair-setup's `"PS-Msg05"` becomes
    /// `00 00 00 00 50 53 2D 4D 73 67 30 35`.
    public static func label(_ text: String) -> Result<AEADNonce, AEADError> {
        guard text.utf8.allSatisfy({ $0 < 0x80 }) else { return .failure(.nonASCIILabel) }
        let bytes = Array(text.utf8)
        guard bytes.count <= 12 else { return .failure(.invalidNonceSize(bytes.count)) }
        return .success(AEADNonce(bytes: [UInt8](repeating: 0, count: 12 - bytes.count) + bytes))
    }

    /// The counter nonce for the current count, moving the count on by one: a stream's frames
    /// each take `next` in turn, and the count is the state threaded between them.
    public static let next = Stateful<UInt64, AEADNonce> { count in
        let nonce = counter(count)
        count &+= 1
        return nonce
    }
}

/// ChaCha20-Poly1305 authenticated encryption (RFC 8439) as a protocol witness.
///
/// The sealed form is `ciphertext ‖ tag`, the layout HomeKit and AirPlay frames carry, with the
/// nonce kept separately. Build the live one (`ChaCha20Poly1305()` from `CalxCryptoLive`) where
/// side effects live, and inject it. Everything returns a `Result`; the curried forms are Kleisli
/// arrows `[UInt8] -> Result<[UInt8], AEADError>`, ready for `>=>`.
public struct ChaCha20Poly1305: Sendable {
    /// The Poly1305 tag length.
    public static let tagByteCount = 16

    private let sealMessage: @Sendable ([UInt8], AEADKey, AEADNonce, [UInt8]) -> Result<[UInt8], AEADError>
    private let openMessage: @Sendable ([UInt8], AEADKey, AEADNonce, [UInt8]) -> Result<[UInt8], AEADError>

    /// An implementation from its two operations, each taking the message, key, nonce and
    /// associated data: `seal` returns `ciphertext ‖ tag`; `open` takes that form, at least
    /// ``tagByteCount`` long, and returns the plaintext.
    public init(
        seal: @escaping @Sendable (_ plaintext: [UInt8], AEADKey, AEADNonce, _ aad: [UInt8]) -> Result<[UInt8], AEADError>,
        open: @escaping @Sendable (_ sealed: [UInt8], AEADKey, AEADNonce, _ aad: [UInt8]) -> Result<[UInt8], AEADError>
    ) {
        sealMessage = seal
        openMessage = open
    }

    /// Encrypts and authenticates `plaintext`, also authenticating (not encrypting) `aad`.
    public func seal(_ plaintext: [UInt8], key: AEADKey, nonce: AEADNonce, authenticating aad: [UInt8] = []) -> Result<[UInt8], AEADError> {
        sealMessage(plaintext, key, nonce, aad)
    }

    /// Checks the tag and decrypts `ciphertext ‖ tag`.
    public func open(_ sealed: [UInt8], key: AEADKey, nonce: AEADNonce, authenticating aad: [UInt8] = []) -> Result<[UInt8], AEADError> {
        sealed.count >= Self.tagByteCount ? openMessage(sealed, key, nonce, aad) : .failure(.truncated(sealed.count))
    }

    /// ``seal(_:key:nonce:authenticating:)`` as a Kleisli arrow over the plaintext.
    public func sealing(
        key: AEADKey,
        nonce: AEADNonce,
        authenticating aad: [UInt8] = []
    ) -> @Sendable ([UInt8]) -> Result<[UInt8], AEADError> {
        { [self] in seal($0, key: key, nonce: nonce, authenticating: aad) }
    }

    /// ``open(_:key:nonce:authenticating:)`` as a Kleisli arrow over the sealed bytes.
    public func opening(
        key: AEADKey,
        nonce: AEADNonce,
        authenticating aad: [UInt8] = []
    ) -> @Sendable ([UInt8]) -> Result<[UInt8], AEADError> {
        { [self] in open($0, key: key, nonce: nonce, authenticating: aad) }
    }

    /// Seals one frame of a stream with the next counter nonce. Each frame takes the counter
    /// from the state and leaves it one higher, so frames never reuse a nonce. The frame forms
    /// are `StatefulTResult`s: chain them with `flatMap` (or `>>-`) and the first failure stops
    /// the chain, the count left just past the frame that failed; see
    /// ``sealFrames(_:key:authenticating:)`` for a whole sequence.
    public func sealFrame(
        _ plaintext: [UInt8],
        key: AEADKey,
        authenticating aad: [UInt8] = []
    ) -> StatefulTResult<UInt64, AEADError, [UInt8]> {
        AEADNonce.next.map { [self] in seal(plaintext, key: key, nonce: $0, authenticating: aad) }.statefulT
    }

    /// Opens one frame of a stream with the next counter nonce; see ``sealFrame(_:key:authenticating:)``.
    public func openFrame(
        _ sealed: [UInt8],
        key: AEADKey,
        authenticating aad: [UInt8] = []
    ) -> StatefulTResult<UInt64, AEADError, [UInt8]> {
        AEADNonce.next.map { [self] in open(sealed, key: key, nonce: $0, authenticating: aad) }.statefulT
    }

    /// Seals every chunk as a frame, counter nonces in order, threading the count:
    ///
    /// ```swift
    /// let (sealed, nextCount) = aead.sealFrames(chunks, key: key).run(0)
    /// ```
    ///
    /// Fails with the first frame's error; the count still moves past every frame attempted.
    public func sealFrames(
        _ chunks: [[UInt8]],
        key: AEADKey,
        authenticating aad: [UInt8] = []
    ) -> StatefulTResult<UInt64, AEADError, [[UInt8]]> {
        frames(chunks) { [self] in sealFrame($0, key: key, authenticating: aad) }
    }

    /// Opens every frame in order with counter nonces; see ``sealFrames(_:key:authenticating:)``.
    public func openFrames(
        _ frames: [[UInt8]],
        key: AEADKey,
        authenticating aad: [UInt8] = []
    ) -> StatefulTResult<UInt64, AEADError, [[UInt8]]> {
        self.frames(frames) { [self] in openFrame($0, key: key, authenticating: aad) }
    }

    private func frames(
        _ inputs: [[UInt8]],
        _ step: @escaping @Sendable ([UInt8]) -> StatefulTResult<UInt64, AEADError, [UInt8]>
    ) -> StatefulTResult<UInt64, AEADError, [[UInt8]]> {
        inputs.reduce(.pure([])) { done, input in
            done.flatMap { outputs in step(input).map { outputs + [$0] } }
        }
    }
}
