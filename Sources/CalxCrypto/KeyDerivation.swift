// SPDX-License-Identifier: Apache-2.0

import DataStructure

/// Why a key derivation has no answer.
public enum KeyDerivationError: Error, Sendable, Hashable {
    /// HKDF produces between 1 and `255 × hash length` bytes (16 320 for SHA-512).
    case invalidOutputLength(requested: Int, maximum: Int)
}

/// HKDF's inputs other than the key material: what a protocol fixes per use.
public struct HKDFParameters: Sendable, Hashable {
    /// The extract step's salt.
    public let salt: [UInt8]
    /// The expand step's context string.
    public let info: [UInt8]
    /// How many bytes to derive.
    public let outputByteCount: Int

    /// Bundles the parameters.
    public init(salt: [UInt8], info: [UInt8], outputByteCount: Int) {
        self.salt = salt
        self.info = info
        self.outputByteCount = outputByteCount
    }

    /// UTF-8 salt and info, as HomeKit writes them (`"Pair-Setup-Encrypt-Salt"`, …).
    public init(salt: String, info: String, outputByteCount: Int) {
        self.init(salt: Array(salt.utf8), info: Array(info.utf8), outputByteCount: outputByteCount)
    }
}

/// HKDF (RFC 5869), extract-then-expand with one hash, as a protocol witness.
///
/// Build the live one (`KeyDerivation.hkdfSHA512()` from `CalxCryptoLive`) where side effects
/// live, and inject it. The output length is checked here, before any implementation runs.
public struct KeyDerivation: Sendable {
    /// The underlying hash's digest length: HKDF derives at most 255 times this.
    public let hashByteCount: Int
    private let deriveKey: @Sendable ([UInt8], HKDFParameters) -> [UInt8]

    /// An implementation from its hash's digest length and its derivation, which may assume a
    /// valid output length.
    public init(hashByteCount: Int, derive: @escaping @Sendable (_ inputKeyMaterial: [UInt8], HKDFParameters) -> [UInt8]) {
        self.hashByteCount = hashByteCount
        deriveKey = derive
    }

    /// `HKDF(ikm, salt, info, L)`.
    public func derive(_ inputKeyMaterial: [UInt8], parameters: HKDFParameters) -> Result<[UInt8], KeyDerivationError> {
        let maximum = 255 * hashByteCount
        return (1...maximum).contains(parameters.outputByteCount)
            ? .success(deriveKey(inputKeyMaterial, parameters))
            : .failure(.invalidOutputLength(requested: parameters.outputByteCount, maximum: maximum))
    }

    /// ``derive(_:parameters:)`` with its parameters read from the environment: one derivation,
    /// configured once, applied to any shared secret.
    public func deriving(_ inputKeyMaterial: [UInt8]) -> ReaderTResult<HKDFParameters, KeyDerivationError, [UInt8]> {
        ReaderTResult { [self] in derive(inputKeyMaterial, parameters: $0) }
    }
}
