// SPDX-License-Identifier: Apache-2.0

@testable import CalxCrypto
import DataStructure
import Testing

// The contract on its own, with no cryptography library: pure parts, and code running on
// injected stand-in implementations.

/// Code written against the witness runs on any implementation: here a transparent stand-in
/// whose "signature" is the key's seed followed by the message's first bytes.
@Suite struct Ed25519WitnessTests {
    let stub = Ed25519(
        verifyingKey: { .success(Ed25519VerifyingKey(bytes: $0.seed.reversed())) },
        sign: { message, key in .success(Array((key.seed + message + [UInt8](repeating: 0, count: 64)).prefix(64))) },
        isValid: { signature, message, key in
            signature == Array((key.bytes.reversed() + message + [UInt8](repeating: 0, count: 64)).prefix(64))
        }
    )
    let key = Ed25519SigningKey(seed: Array(0..<32))

    @Test func readersRunOnTheInjectedImplementation() throws {
        let message: [UInt8] = [9, 8, 7]
        let signed = try unwrap(Ed25519.signing(message, with: key).run(stub))
        #expect(signed == Array(0..<32) + [9, 8, 7] + [UInt8](repeating: 0, count: 29))
        let verifyingKey = try unwrap(Ed25519.derivingVerifyingKey(for: key).run(stub))
        #expect(Ed25519.verifying(signed, for: message, with: verifyingKey).run(stub) == .success(message))
        #expect(Ed25519.verifying(signed, for: [1], with: verifyingKey).run(stub) == .failure(.invalidSignature))
    }

    @Test func readersChainAndStopAtTheFirstFailure() {
        let message: [UInt8] = [4, 2]
        let signAndVerify = Ed25519.derivingVerifyingKey(for: key).flatMap { verifyingKey in
            Ed25519.signing(message, with: key).flatMap { Ed25519.verifying($0, for: message, with: verifyingKey) }
        }
        #expect(signAndVerify.run(stub) == .success(message))
        let failing = Ed25519(
            verifyingKey: { _ in .failure(.invalidKeySize(0)) },
            sign: { _, _ in .success([]) },
            isValid: { _, _, _ in true }
        )
        #expect(signAndVerify.mapError(CalxCryptoError.signature).run(failing) == .failure(.signature(.invalidKeySize(0))))
    }

    @Test func sameInputsSameSignature() {
        let first = stub.sign([1, 2], with: key)
        let second = stub.sign([1, 2], with: key)
        #expect(first == second)
    }
}

/// Stand-in implementations: the library's plumbing (length checks, Kleisli arrows, frame counters,
/// readers) is tested without any real cryptography.
@Suite struct ContractPlumbingTests {
    /// "Seals" by appending 16 bytes of the counter nonce's low byte as the tag; opens by checking it.
    let aead = ChaCha20Poly1305(
        seal: { plaintext, _, nonce, _ in .success(plaintext + [UInt8](repeating: nonce.bytes[4], count: 16)) },
        open: { sealed, _, nonce, _ in
            let tagMatches = sealed.suffix(16) == [UInt8](repeating: nonce.bytes[4], count: 16)
            return tagMatches ? .success(Array(sealed.dropLast(16))) : .failure(.authenticationFailure)
        }
    )
    let key = AEADKey(bytes: [UInt8](repeating: 1, count: 32))

    @Test func nonceBuilders() {
        #expect(AEADNonce.counter(1).bytes == [0, 0, 0, 0, 1, 0, 0, 0, 0, 0, 0, 0])
        #expect(AEADNonce.counter(0x0102_0304_0506_0708).bytes == [0, 0, 0, 0, 8, 7, 6, 5, 4, 3, 2, 1])
        #expect(AEADNonce.label("PS-Msg05").map(\.bytes) == .success(bytes("000000005053") + Array("-Msg05".utf8)))
        #expect(AEADNonce.label("Control-Salt!").map(\.bytes) == .failure(.invalidNonceSize(13)))
        #expect(AEADNonce.label("PS-Msg0é").map(\.bytes) == .failure(.nonASCIILabel))
    }

    @Test func keysAndNoncesAreSizeChecked() {
        #expect(AEADKey.make([1, 2]) == .failure(.invalidKeySize(2)))
        #expect(AEADKey.make(Array(0x80...0x9F)) == .success(AEADKey(bytes: Array(0x80...0x9F))))
        #expect(AEADNonce.make([1]) == .failure(.invalidNonceSize(1)))
        #expect(AEADNonce.make([UInt8](repeating: 7, count: 12)) == .success(AEADNonce(bytes: [UInt8](repeating: 7, count: 12))))
    }

    @Test func truncatedFramesNeverReachTheImplementation() {
        #expect(aead.open([1, 2, 3], key: key, nonce: .counter(0)) == .failure(.truncated(3)))
    }

    @Test func framesThreadTheCounter() {
        let chunks: [[UInt8]] = [[1], [2, 2], [3, 3, 3]]
        let (sealed, next) = aead.sealFrames(chunks, key: key).run(5)
        #expect(next == 8)
        #expect(sealed.map { $0.map(\.last) } == .success([5, 6, 7]))
        #expect(sealed.flatMap { aead.openFrames($0, key: key).eval(5) } == .success(chunks))
        #expect(sealed.flatMap { aead.openFrames($0, key: key).eval(6) } == .failure(.authenticationFailure))
    }

    @Test func chainedFramesStopAtTheFirstFailureWithTheCountPastIt() {
        let forged = [UInt8](repeating: 0xFF, count: 17)
        let chain = aead.openFrame([1] + [UInt8](repeating: 5, count: 16), key: key)
            .flatMap { first in aead.openFrame(forged, key: key).map { [first, $0] } }
            .flatMap { opened in aead.openFrame([3] + [UInt8](repeating: 7, count: 16), key: key).map { opened + [$0] } }
        let (opened, next) = chain.run(5)
        #expect(opened == .failure(.authenticationFailure))
        #expect(next == 7)
    }

    @Test func hkdfLengthIsCheckedBeforeTheImplementation() {
        let derivation = KeyDerivation(hashByteCount: 64) { ikm, parameters in Array(ikm.prefix(parameters.outputByteCount)) }
        let tooLong = HKDFParameters(salt: [], info: [], outputByteCount: 255 * 64 + 1)
        #expect(derivation.derive([1], parameters: tooLong) == .failure(.invalidOutputLength(requested: 16_321, maximum: 16_320)))
        #expect(derivation.derive([1, 2, 3], parameters: HKDFParameters(salt: [], info: [], outputByteCount: 2)) == .success([1, 2]))
    }

    @Test func x25519PeerKeySizeIsChecked() {
        let x25519 = X25519(
            publicKey: { .success($0.bytes) },
            sharedSecret: { key, peer in .success(zip(key.bytes, peer).map { $0 ^ $1 }) }
        )
        let key = X25519PrivateKey(bytes: [UInt8](repeating: 3, count: 32))
        #expect(x25519.sharedSecret(key, peerPublicKey: [1]) == .failure(.invalidKeySize(1)))
        #expect(x25519.sharedSecret(with: [UInt8](repeating: 3, count: 32)).run(key) == .success([UInt8](repeating: 0, count: 32)))
        #expect(X25519PrivateKey.make([1]) == .failure(.invalidKeySize(1)))
    }
}

/// The SRP hash inputs, as classic printers.
@Suite struct TranscriptTests {
    let group = SRPGroup(modulus: 0x01_0000, generator: 2)

    @Test func paddedFillsToTheModulusLengthAndNeverTruncates() {
        #expect(Transcript.written(Transcript.padded(in: group), 0x0102) == [0, 1, 2])
        #expect(Transcript.written(Transcript.padded(in: group), 0) == [0, 0, 0])
        #expect(Transcript.written(Transcript.padded(in: group), 0x0102_0304) == [1, 2, 3, 4])
        #expect(Transcript.written(Transcript.minimal, 0x0102) == [1, 2])
    }

    @Test func productPrintsAPairAndCombinePrintsOneValueTwice() {
        let pair = Transcript.padded(in: group).product(Transcript.minimal)
        #expect(Transcript.written(pair, (1, 0x0203)) == [0, 0, 1, 2, 3])
        let labelled = Transcript.Printer<[UInt8]>.combine(Transcript.literal("x:"), Transcript.bytes)
        #expect(Transcript.written(labelled, [7]) == Array("x:".utf8) + [7])
    }
}
