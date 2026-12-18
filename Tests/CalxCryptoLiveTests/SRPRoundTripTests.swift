// SPDX-License-Identifier: Apache-2.0

#if CalxCryptoLive
    import BigInteger
    @testable import CalxCrypto
    import CalxCryptoLive
    import Modular
    import Testing

    /// A test-only SRP-6a server from the same formulas: `v = gˣ`, `B = k·v + gᵇ`, `S = (A·vᵘ)ᵇ`.
    private struct FakeServer {
        let configuration: SRPConfiguration
        let salt: [UInt8]
        let verifier: BigUInt
        let privateKey: BigUInt

        var publicKey: BigUInt {
            let modulus = configuration.group.modulus
            let gb = (try? SRP.power(privateKey, configuration).get()) ?? .zero
            return (SRP.multiplier(configuration) * verifier + gb) % modulus
        }

        /// `M2` when `M1` checks out, else `nil`.
        func answer(
            clientPublicKey bytes: [UInt8],
            clientProof: [UInt8],
            username: [UInt8]
        ) -> (serverProof: [UInt8], sessionKey: [UInt8])? {
            let group = configuration.group
            let clientKey = BigUInt(bigEndian: bytes)
            let scrambler = SRP.scrambler(clientPublicKey: clientKey, serverPublicKey: publicKey, configuration)
            let base = clientKey * ((try? verifier.power(scrambler, modulo: group.modulus).get()) ?? .zero) % group.modulus
            let secret = (try? base.power(privateKey, modulo: group.modulus).get()) ?? .zero
            let sessionKey = SRP.sessionKey(secret: secret, configuration)
            let expected = SRP.clientProof(
                username: username,
                salt: salt,
                clientPublicKey: clientKey,
                serverPublicKey: publicKey,
                sessionKey: sessionKey,
                configuration
            )
            guard expected == clientProof else { return nil }
            let serverProof = SRP.serverProof(clientPublicKey: clientKey, clientProof: clientProof, sessionKey: sessionKey, configuration)
            return (serverProof, sessionKey)
        }
    }

    @Suite struct SRPRoundTripTests {
        @Test(arguments: [SRPEncoding.appleHomeKit, .padded])
        func clientAndServerAgree(encoding: SRPEncoding) throws {
            var generator = SplitMix64(seed: 2_026)
            let configuration = SRPConfiguration(group: .rfc5054Group3072, encoding: encoding, hash: .sha512)
            let username = Array("Pair-Setup".utf8)
            for round in 0..<4 {
                let password = Array("123-45-67\(round)".utf8)
                let salt = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
                let passwordKey = SRP.passwordKey(salt: salt, username: username, password: password, Hash.sha512)
                let server = try FakeServer(
                    configuration: configuration,
                    salt: salt,
                    verifier: SRP.power(passwordKey, configuration).get(),
                    privateKey: BigUInt.random(bitCount: 256, using: &generator)
                )
                let client = try unwrap(SRPClient.make(
                    configuration: configuration,
                    username: username,
                    password: password,
                    privateKey: BigUInt.random(bitCount: 256, using: &generator)
                ))
                let proof = try client.respond(salt: salt, serverPublicKey: server.publicKey.bigEndianBytes).get()
                let answer = try #require(server.answer(clientPublicKey: proof.publicKey, clientProof: proof.proof, username: username))
                #expect(proof.verify(serverProof: answer.serverProof) == .success(SRPSession(sessionKey: answer.sessionKey)))
            }
        }

        @Test func wrongPasswordIsCaughtByTheServer() throws {
            let configuration = SRPConfiguration.homeKit(sha512: .sha512)
            let salt: [UInt8] = [1, 2, 3, 4]
            let username = Array("Pair-Setup".utf8)
            let passwordKey = SRP.passwordKey(salt: salt, username: username, password: Array("111-22-333".utf8), Hash.sha512)
            let server = try FakeServer(
                configuration: configuration,
                salt: salt,
                verifier: SRP.power(passwordKey, configuration).get(),
                privateKey: 0xDEAD_BEEF
            )
            let client = try unwrap(SRPClient.make(
                configuration: configuration,
                username: username,
                password: Array("111-22-334".utf8),
                privateKey: 0xC0FFEE
            ))
            let proof = try client.respond(salt: salt, serverPublicKey: server.publicKey.bigEndianBytes).get()
            #expect(server.answer(clientPublicKey: proof.publicKey, clientProof: proof.proof, username: username) == nil)
        }
    }

    @Suite struct SRPErrorTests {
        let configuration = SRPConfiguration.homeKit(sha512: .sha512)

        private func client() throws -> SRPClient {
            try unwrap(SRPClient.make(configuration: configuration, username: [1], password: [2], privateKey: 12_345))
        }

        @Test func privateKeyZeroModN() {
            #expect(SRPClient.make(configuration: configuration, username: [], password: [], privateKey: 0)
                .map(\.publicKey) == .failure(.invalidPrivateKey))
            #expect(
                SRPClient.make(configuration: configuration, username: [], password: [], privateKey: configuration.group.modulus)
                    .map(\.publicKey) == .failure(.invalidPrivateKey)
            )
        }

        @Test func serverPublicKeyZeroModN() throws {
            #expect(try client().respond(salt: [1], serverPublicKey: []).map(\.proof) == .failure(.invalidServerPublicKey))
            #expect(try client().respond(salt: [1], serverPublicKey: [0, 0]).map(\.proof) == .failure(.invalidServerPublicKey))
            #expect(
                try client().respond(salt: [1], serverPublicKey: configuration.group.modulus.bigEndianBytes)
                    .map(\.proof) == .failure(.invalidServerPublicKey)
            )
        }

        @Test func serverPublicKeyTooLong() throws {
            #expect(
                try client().respond(salt: [1], serverPublicKey: [UInt8](repeating: 1, count: 385))
                    .map(\.proof) == .failure(.invalidLength(.serverPublicKey, expected: 384, actual: 385))
            )
        }

        @Test func serverProofWrongLength() throws {
            let proof = try client().respond(salt: [1], serverPublicKey: [7]).get()
            #expect(proof.verify(serverProof: [1, 2, 3]) == .failure(.invalidLength(.serverProof, expected: 64, actual: 3)))
        }

        @Test func groupValidation() {
            #expect(SRPGroup.make(modulus: 2, generator: 1) == .failure(.invalidGroup))
            #expect(SRPGroup.make(modulus: 23, generator: 23) == .failure(.invalidGroup))
            #expect(SRPGroup.make(modulus: 23, generator: 5) == .success(SRPGroup(modulus: 23, generator: 5)))
        }

        @Test func builtInGroupsAreTheRFCPrimes() {
            #expect(SRPGroup.rfc5054Group3072.modulus.bitWidth >= 3_072)
            #expect(SRPGroup.rfc5054Group3072.byteCount == 384)
            #expect(SRPGroup.rfc5054Group1024.byteCount == 128)
            #expect(SRPGroup.rfc5054Group1024.modulus.isProbablePrime(witnesses: [2, 3, 5, 7, 11, 13]))
        }

        @Test func constantTimeComparison() {
            #expect(constantTimeEquals([1, 2, 3], [1, 2, 3]))
            #expect(!constantTimeEquals([1, 2, 3], [1, 2, 4]))
            #expect(!constantTimeEquals([1, 2], [1, 2, 3]))
        }
    }

#endif
