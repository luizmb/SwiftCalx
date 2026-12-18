// SPDX-License-Identifier: Apache-2.0

#if CalxCryptoLive
    @testable import CalxCrypto
    import CalxCryptoLive
    import CoreFPOperators
    import DataStructure
    import Testing

    /// RFC 8439 §2.8.2.
    @Suite struct ChaCha20Poly1305Tests {
        let aead = ChaCha20Poly1305()
        let key = AEADKey(bytes: Array(0x80...0x9F))
        let nonce = AEADNonce(bytes: [0x07, 0x00, 0x00, 0x00, 0x40, 0x41, 0x42, 0x43, 0x44, 0x45, 0x46, 0x47])
        let aad = bytes("50515253c0c1c2c3c4c5c6c7")
        let plaintext = Array(
            "Ladies and Gentlemen of the class of '99: If I could offer you only one tip for the future, sunscreen would be it.".utf8
        )
        let sealed = bytes(
            """
            d31a8d34648e60db7b86afbc53ef7ec2a4aded51296e08fea9e2b5a736ee62d63dbea45e8ca9671282fafb69da92728b\
            1a71de0a9e060b2905d6a5b67ecd3b3692ddbd7f2d778b8c9803aee328091b58fab324e4fad675945585808b4831d7bc\
            3ff4def08e4b7a9de576d26586cec64b6116\
            1ae10b594f09e26a7e902ecbd0600691
            """
        )

        @Test func sealMatchesRFC8439() {
            #expect(aead.seal(plaintext, key: key, nonce: nonce, authenticating: aad) == .success(sealed))
        }

        @Test func openMatchesRFC8439() {
            #expect(aead.open(sealed, key: key, nonce: nonce, authenticating: aad) == .success(plaintext))
        }

        @Test func tamperingIsRejected() {
            var flipped = sealed
            flipped[3] ^= 1
            #expect(aead.open(flipped, key: key, nonce: nonce, authenticating: aad) == .failure(.authenticationFailure))
            #expect(aead.open(sealed, key: key, nonce: nonce) == .failure(.authenticationFailure))
            #expect(aead.open([1, 2, 3], key: key, nonce: nonce) == .failure(.truncated(3)))
        }

        @Test func kleisliRoundTrip() {
            let roundTrip = aead.sealing(key: key, nonce: nonce) >=> aead.opening(key: key, nonce: nonce)
            #expect(roundTrip(plaintext) == .success(plaintext))
        }

        @Test func framesUseConsecutiveCounterNonces() {
            let chunks: [[UInt8]] = [[1], [2, 2], [3, 3, 3]]
            let (sealedFrames, next) = aead.sealFrames(chunks, key: key).runStateful(5)
            #expect(next == 8)
            let expected = chunks.enumerated().map { offset, chunk in
                (try? aead.seal(chunk, key: key, nonce: .counter(UInt64(5 + offset))).get()) ?? []
            }
            #expect(sealedFrames == .success(expected))
            #expect(aead.openFrames(expected, key: key).eval(5) == .success(chunks))
            #expect(aead.openFrames(expected, key: key).eval(6) == .failure(.authenticationFailure))
        }
    }

    /// RFC 5869 Appendix A.1, through the generic HKDF (macOS 11+ on Apple platforms).
    @Suite struct KeyDerivationTests {
        let parameters = HKDFParameters(salt: bytes("000102030405060708090a0b0c"), info: bytes("f0f1f2f3f4f5f6f7f8f9"), outputByteCount: 42)

        @Test func matchesRFC5869() {
            guard #available(macOS 11.0, iOS 14.0, tvOS 14.0, watchOS 7.0, *) else { return }
            #expect(
                KeyDerivation.hkdfSHA256.derive([UInt8](repeating: 0x0B, count: 22), parameters: parameters)
                    == .success(bytes("3cb25f25faacd57a90434f64d0362f2a2d2d0a90cf1a5a4c5db02d56ecc4c5bf34007208d5b887185865"))
            )
        }

        @Test func outputLengthIsChecked() {
            guard #available(macOS 11.0, iOS 14.0, tvOS 14.0, watchOS 7.0, *) else { return }
            let tooLong = HKDFParameters(salt: [], info: [], outputByteCount: 255 * 64 + 1)
            #expect(KeyDerivation.hkdfSHA512.derive([1], parameters: tooLong) == .failure(.invalidOutputLength(
                requested: 16_321,
                maximum: 16_320
            )))
            let empty = HKDFParameters(salt: [], info: [], outputByteCount: 0)
            #expect(KeyDerivation.hkdfSHA512.derive([1], parameters: empty) == .failure(.invalidOutputLength(
                requested: 0,
                maximum: 16_320
            )))
        }

        @Test func readerFormReadsItsParameters() {
            guard #available(macOS 11.0, iOS 14.0, tvOS 14.0, watchOS 7.0, *) else { return }
            let homeKit = HKDFParameters(salt: "Pair-Setup-Encrypt-Salt", info: "Pair-Setup-Encrypt-Info", outputByteCount: 32)
            let derived = KeyDerivation.hkdfSHA512.deriving([1, 2, 3]).runReader(homeKit)
            #expect(derived == KeyDerivation.hkdfSHA512.derive([1, 2, 3], parameters: homeKit))
            #expect(derived.map(\.count) == .success(32))
        }
    }

    /// The live witness against RFC 8032 §7.1, test 1.
    @Suite struct Ed25519LiveTests {
        let ed25519 = Ed25519()
        let seed = bytes("9d61b19deffd5a60ba844af492ec2cc44449c5697b326919703bac031cae7f60")
        let publicKey = bytes("d75a980182b10ab7d54bfed3c964073a0ee172f3daa62325af021a68f707511a")
        let signature = bytes(
            """
            e5564300c360ac729086e2cc806e828a84877f1eb8e5d974d873e065224901555fb8821590a33bacc61e39701cf9b46b\
            d25bf5f0595bbe24655141438e7a100b
            """
        )

        @Test func publicKeyFromSeed() throws {
            let key = try unwrap(Ed25519SigningKey.make(seed: seed))
            #expect(ed25519.verifyingKey(for: key) == .success(Ed25519VerifyingKey(bytes: publicKey)))
            #expect(Ed25519.derivingVerifyingKey(for: key).runReader(ed25519) == .success(Ed25519VerifyingKey(bytes: publicKey)))
        }

        @Test func rfcSignatureVerifies() throws {
            let key = try unwrap(Ed25519VerifyingKey.make(publicKey))
            #expect(ed25519.verify(signature, for: [], with: key) == .success([]))
            #expect(ed25519.verify(signature, for: [0], with: key) == .failure(.invalidSignature))
            #expect(!ed25519.isValid(Array(signature.dropLast()), for: [], with: key))
            #expect(!ed25519.isValid(signature, for: [], with: Ed25519VerifyingKey(bytes: [UInt8](repeating: 0xFF, count: 32))))
        }

        @Test func signThenVerify() throws {
            let key = try unwrap(Ed25519SigningKey.make(seed: seed))
            let verifyingKey = try unwrap(ed25519.verifyingKey(for: key))
            let message = Array("accessory".utf8)
            let signed = try unwrap(Ed25519.signing(message, with: key).runReader(ed25519))
            #expect(signed.count == 64)
            #expect(Ed25519.verifying(signed, for: message, with: verifyingKey).runReader(ed25519) == .success(message))
        }

        /// Off Apple platforms swift-crypto uses BoringSSL, whose signatures are RFC 8032's
        /// deterministic ones. CryptoKit's (Apple platforms) are randomized, so this can't hold there.
        @Test func deterministicWithoutCryptoKit() throws {
            #if !canImport(CryptoKit)
                let key = try unwrap(Ed25519SigningKey.make(seed: seed))
                #expect(ed25519.sign([], with: key) == .success(signature))
            #endif
        }

        @Test func keysAreSizeChecked() {
            #expect(Ed25519SigningKey.make(seed: [1]).map(\.seed) == .failure(.invalidKeySize(1)))
            #expect(Ed25519VerifyingKey.make([1, 2]) == .failure(.invalidKeySize(2)))
        }
    }

    /// RFC 7748 §6.1.
    @Suite struct X25519Tests {
        let x25519 = X25519()
        let alice = bytes("77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a")
        let alicePublic = bytes("8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a")
        let bob = bytes("5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb")
        let bobPublic = bytes("de9edb7d7b7dc1b4d35b61c2ece435373f8343c85b78674dadfc7e146f882b4f")
        let shared = bytes("4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742")

        @Test func matchesRFC7748() throws {
            let aliceKey = try X25519PrivateKey.make(alice).get()
            let bobKey = try X25519PrivateKey.make(bob).get()
            #expect(x25519.publicKey(for: aliceKey) == .success(alicePublic))
            #expect(x25519.publicKey(for: bobKey) == .success(bobPublic))
            #expect(x25519.sharedSecret(aliceKey, peerPublicKey: bobPublic) == .success(shared))
            #expect(x25519.sharedSecret(with: alicePublic).runReader(bobKey) == .success(shared))
        }

        @Test func badKeys() throws {
            #expect(X25519PrivateKey.make([1]).map(\.bytes) == .failure(.invalidKeySize(1)))
            let aliceKey = try X25519PrivateKey.make(alice).get()
            #expect(x25519.sharedSecret(aliceKey, peerPublicKey: [1, 2]) == .failure(.invalidKeySize(2)))
            #expect(x25519.sharedSecret(aliceKey, peerPublicKey: [UInt8](repeating: 0, count: 32)) == .failure(.invalidPublicKey))
        }
    }

    @Suite struct HashingTests {
        @Test func sha512OfABC() {
            #expect(
                Hash.sha512.digest(Array("abc".utf8)) == bytes(
                    """
                    ddaf35a193617abacc417349ae20413112e6fa4e89a97ea20a9eeee64b55d39a\
                    2192992a274fc1a836ba3c23a3feebbd454d4423643ce80e2a9ac94fa54ca49f
                    """
                )
            )
        }

        @Test func foldOverChunksEqualsOneShot() {
            let chunks: [[UInt8]] = [Array("The quick ".utf8), [], Array("brown fox".utf8), [0, 255]]
            #expect(Hash.sha512.digest(chunks: chunks) == Hash.sha512.digest(chunks.flatMap(\.self)))
            #expect(Hash.sha256.digest(chunks: [[UInt8]]()) == Hash.sha256.digest([]))
        }
    }

#endif
