// SPDX-License-Identifier: Apache-2.0

// The live implementations of CalxCrypto's contracts, over swift-crypto (CryptoKit on Apple
// platforms, BoringSSL elsewhere). Build them once, where the program keeps its side effects:
//
//     struct World {
//         let sha512 = Hash.sha512
//         let aead = ChaCha20Poly1305()
//         let ed25519 = Ed25519()
//         let x25519 = X25519()
//     }
//
// Everything is behind the `CalxCryptoLive` trait; without it this module is empty and
// swift-crypto isn't resolved:
//
//     .package(url: "https://github.com/luizmb/SwiftCalx.git", from: "…", traits: ["CalxCryptoLive"])

#if CalxCryptoLive
    import CalxCrypto
    import Crypto

    /// The one place swift-crypto's throwing calls become values. Callers check sizes and formats
    /// first, so whatever is still thrown has one meaning, given here as `failure`.
    func attempt<Success, Failure: Error>(_ failure: Failure, _ body: () throws -> Success) -> Result<Success, Failure> {
        (try? body()).map(Result.success) ?? .failure(failure)
    }

    public extension Hash {
        /// SHA-512: HomeKit's and AirPlay's SRP and HKDF hash.
        static let sha512 = swiftCrypto(SHA512.self)
        /// SHA-384.
        static let sha384 = swiftCrypto(SHA384.self)
        /// SHA-256.
        static let sha256 = swiftCrypto(SHA256.self)
        /// SHA-1. Broken for collision resistance; here for protocols and test vectors that use it
        /// (RFC 5054's SRP vectors).
        static let insecureSHA1 = swiftCrypto(Insecure.SHA1.self)

        /// Any swift-crypto hash function, folding chunks into its running state.
        static func swiftCrypto<H: HashFunction>(_: H.Type) -> Hash {
            Hash(byteCount: H.Digest.byteCount) { chunks in
                Array(chunks.reduce(into: H()) { running, chunk in running.update(data: chunk) }.finalize())
            }
        }
    }

    /// swift-crypto hands HKDF to CryptoKit on Apple platforms, which has it from macOS 11, iOS 14,
    /// tvOS 14 and watchOS 7. The contract itself works everywhere.
    @available(macOS 11.0, iOS 14.0, tvOS 14.0, watchOS 7.0, *)
    public extension KeyDerivation {
        /// HKDF-SHA-512, the variant HomeKit and AirPlay pairing use.
        static var hkdfSHA512: KeyDerivation { hkdf(SHA512.self) }
        /// HKDF-SHA-256.
        static var hkdfSHA256: KeyDerivation { hkdf(SHA256.self) }

        /// HKDF with any swift-crypto hash function.
        static func hkdf<H: HashFunction>(_: H.Type) -> KeyDerivation {
            KeyDerivation(hashByteCount: H.Digest.byteCount) { inputKeyMaterial, parameters in
                let key = HKDF<H>.deriveKey(
                    inputKeyMaterial: SymmetricKey(data: inputKeyMaterial),
                    salt: parameters.salt,
                    info: parameters.info,
                    outputByteCount: parameters.outputByteCount
                )
                return key.withUnsafeBytes { Array($0) }
            }
        }
    }

    public extension ChaCha20Poly1305 {
        /// The live implementation, over swift-crypto's `ChaChaPoly`.
        init() {
            self.init(
                seal: { plaintext, key, nonce, aad in
                    attempt(.sealFailed) {
                        let box = try ChaChaPoly.seal(
                            plaintext,
                            using: SymmetricKey(data: key.bytes),
                            nonce: ChaChaPoly.Nonce(data: nonce.bytes),
                            authenticating: aad
                        )
                        return Array(box.ciphertext) + Array(box.tag)
                    }
                },
                open: { sealed, key, nonce, aad in
                    attempt(.authenticationFailure) {
                        let box = try ChaChaPoly.SealedBox(
                            nonce: ChaChaPoly.Nonce(data: nonce.bytes),
                            ciphertext: sealed.dropLast(ChaCha20Poly1305.tagByteCount),
                            tag: sealed.suffix(ChaCha20Poly1305.tagByteCount)
                        )
                        return try Array(ChaChaPoly.open(box, using: SymmetricKey(data: key.bytes), authenticating: aad))
                    }
                }
            )
        }
    }

    public extension Ed25519 {
        /// The live implementation, over swift-crypto: CryptoKit on Apple platforms (randomized
        /// signatures), BoringSSL elsewhere (RFC 8032's deterministic ones).
        init() {
            self.init(
                verifyingKey: { key in
                    attempt(.signingFailed) { try Curve25519.Signing.PrivateKey(rawRepresentation: key.seed) }
                        .flatMap { Ed25519VerifyingKey.make(Array($0.publicKey.rawRepresentation)) }
                },
                sign: { message, key in
                    attempt(.signingFailed) {
                        try Array(Curve25519.Signing.PrivateKey(rawRepresentation: key.seed).signature(for: message))
                    }
                },
                isValid: { signature, message, key in
                    let publicKey = try? Curve25519.Signing.PublicKey(rawRepresentation: key.bytes)
                    return signature.count == Ed25519.signatureByteCount && (publicKey?.isValidSignature(signature, for: message) ?? false)
                }
            )
        }
    }

    public extension X25519 {
        /// The live implementation, over swift-crypto's `Curve25519.KeyAgreement`.
        init() {
            self.init(
                publicKey: { key in
                    attempt(.invalidPrivateKey) { try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key.bytes) }
                        .map { Array($0.publicKey.rawRepresentation) }
                },
                sharedSecret: { key, peerPublicKey in
                    attempt(.invalidPublicKey) {
                        try Curve25519.KeyAgreement.PrivateKey(rawRepresentation: key.bytes)
                            .sharedSecretFromKeyAgreement(with: Curve25519.KeyAgreement.PublicKey(rawRepresentation: peerPublicKey))
                            .withUnsafeBytes { Array($0) }
                    }
                }
            )
        }
    }

#endif
