// SPDX-License-Identifier: Apache-2.0

#if CalxCryptoLive
    import BigInteger
    @testable import CalxCrypto
    import CalxCryptoLive
    import Testing

    /// Where the HomeKit encodings disagree: `A` or `S` with a leading zero byte. Reference values
    /// from an independent Python implementation, with the HAP test vectors' salt, password and `b`.
    @Suite struct SRPEncodingTests {
        let salt = bytes("beb25379d1a8581eb5a727673a2441ee")
        let serverPublicKey = bytes(
            """
            40f57088a482d4c7733384fe0d301fddca9080ad7d4f6fdf09a01006c3cb6d562e41639ae8fa21de3b5dba7585b27558\
            9bdb279863c562807b2b99083cd1429cdbe89e25bfbd7e3cad3173b2e3c5a0b174da6d5391e6a06e465f037a40062548\
            39a56bf76da84b1c94e0ae208576156fe5c140a4ba4ffc9e38c3b07b88845fc6f7ddda93381fe0ca6084c4cd2d336e54\
            51c464ccb6ec65e7d16e548a273e826284af2559b6264274215960fff47bdd63d3aff064d6137af769661c9d4fee4738\
            2603c88eaa0980581d07758461b777e4356dda5835198b51feea308d70f75450b71675c08c7d8302fd7539dd1ff2a11c\
            b4258aa70d234436aa42b6a0615f3f915d55cc3b966b2716b36e4d1a06ce5e5d2ea3bee5a1270e8751da45b60b997b0f\
            fdb0f9962fee4f03bee780ba0a845b1d9271421783ae6601a61ea2e342e4f2e8bc935a409ead19f221bd1b74e2964dd1\
            9fc845f60efc09338b60b6b256d8cac889cca306cc370a0b18c8b886e95da0af5235fef4393020d2b7f3056904759042
            """
        )

        @Test(arguments: [
            (
                SRPEncoding.appleHomeKit,
                """
                be34bb1dd53973f5b8a9346e4c7ac5d91c8f02ae726959dd9973ba842a01aaaa5bf791e4504d8439c2aded5aed3b7fdf\
                664af64dbc6b3e42bfc9fb156e077b0e
                """,
                """
                04d33e80b2f8b1059cba152955501e6af7b81b9cd47c2cdd93e1f875027246c6864f5c8f9f4cb2cea23f3d38df5c32e7\
                150d99b589be4a03a173aad42fb5d9ce
                """,
                """
                566f5c776d032916cc96722a23cde477322db011786eb47d1f222e89762eac5bf0ce04d6a44120a5284e9a5a3356ca99\
                8bfbee152702c80954cc3c0995d1e77c
                """
            ),
            (
                SRPEncoding.padded,
                """
                be34bb1dd53973f5b8a9346e4c7ac5d91c8f02ae726959dd9973ba842a01aaaa5bf791e4504d8439c2aded5aed3b7fdf\
                664af64dbc6b3e42bfc9fb156e077b0e
                """,
                """
                3bfee86b214812e2b0f6a7c7be8cf44b43caa83be5ce71fba8736efb9df28d69ddfef9b60674f57957b83ca7a0bb3c89\
                f3b8e1ba39f018106efcb5e47ab3c9a2
                """,
                """
                6d8de3d9350bf81d55d354b0c9b1629bd4e4fe9d82d45e7128e163282fd9dba1ff0c6ad7347da8ea6b95da02e032a2cb\
                489e1a6131d1fb9983e2c1da46cf169d
                """
            )
        ])
        func leadingZeroInClientPublicKey(encoding: SRPEncoding, sessionKey: String, clientProof: String, serverProof: String) throws {
            let privateKey = "630749db1f3e83f5fe841473af431a11c6c3a720cfa190cd1862c57277fd407a"
            try check(privateKey: privateKey, encoding, sessionKey, clientProof, serverProof)
        }

        @Test(arguments: [
            (
                SRPEncoding.appleHomeKit,
                """
                88fe89e054002f74bc6935204b4948c3e08442b1e6f3ddba40a73088fa773770b9329bb61cc030df4487d6c8de57e96a\
                5936eafb8f141a84e17eb0112e8eceb9
                """,
                """
                0ae0cafcb08f95b7db4f73beaf20a3ac9083adde937585d302f1abc814b5af9306a4d044c58cba9a0a57508398294ea8\
                38ee2e315d619d6a6a29c44197894ec9
                """,
                """
                8e11daefa91e27bd32a3089fd9f8e6c76d1d988f7b7d4651f3a3d8bad33a1b05a93d1614b626f4683c0d91b9359dfe22\
                44678e450af3395e258763f71b560f0b
                """
            ),
            (
                SRPEncoding.padded,
                """
                9606c246f84d2f181305a6c8a2805cd72b82dcbdf04e6903ae398f5862a62a1f629365c30183ee5b99d1bf08a9fdbead\
                150d383cc1f48bfbf6115420a90e3faf
                """,
                """
                9cc4a47cae23a123685198aa750c5f50c073cce0c814524a24db0b0b95ca799ab4abc7c3c444b9688dd29f49024af571\
                bbf09efd4d22877f88a15e3d63978234
                """,
                """
                e9b178dfe212f221c17af492bc3f24e762ae064d3ed54487f05b460824e7f26bfe124fdb433f4fec37d6fc726ff09fe0\
                e81613edcb437bcbce67f4d04b535479
                """
            )
        ])
        func leadingZeroInSharedSecret(encoding: SRPEncoding, sessionKey: String, clientProof: String, serverProof: String) throws {
            let privateKey = "c5533b4ae79c9f9e0aa0b2ccdc4e0f5480db7985a6836fcb4eaf157fe063b175"
            try check(privateKey: privateKey, encoding, sessionKey, clientProof, serverProof)
        }

        private func check(
            privateKey: String,
            _ encoding: SRPEncoding,
            _ sessionKey: String,
            _ clientProof: String,
            _ serverProof: String
        ) throws {
            let configuration = SRPConfiguration(group: .rfc5054Group3072, encoding: encoding, hash: .sha512)
            let client = try unwrap(SRPClient.make(
                configuration: configuration,
                username: Array("alice".utf8),
                password: Array("password123".utf8),
                privateKey: BigUInt(bigEndian: bytes(privateKey))
            ))
            let proof = try client.respond(salt: salt, serverPublicKey: serverPublicKey).get()
            #expect(proof.publicKey.count == 384)
            #expect(proof.sessionKey == bytes(sessionKey))
            #expect(proof.proof == bytes(clientProof))
            #expect(proof.verify(serverProof: bytes(serverProof)) == .success(SRPSession(sessionKey: bytes(sessionKey))))
        }
    }

    /// RFC 5054 Appendix B: SHA-1, the 1024-bit group, through the same formulas.
    @Suite struct SRPRFC5054Tests {
        let configuration = SRPConfiguration(group: .rfc5054Group1024, encoding: .padded, hash: .insecureSHA1)
        let salt = bytes("beb25379d1a8581eb5a727673a2441ee")
        let privateKey = BigUInt(bigEndian: bytes("60975527035cf2ad1989806f0407210bc81edc04e2762a56afd529ddda2d4393"))
        let passwordKey = SRP.passwordKey(
            salt: bytes("beb25379d1a8581eb5a727673a2441ee"),
            username: Array("alice".utf8),
            password: Array("password123".utf8),
            Hash.insecureSHA1
        )
        let clientPublicKey = BigUInt(bigEndian: bytes(
            """
            61d5e490f6f1b79547b0704c436f523dd0e560f0c64115bb72557ec44352e8903211c04692272d8b2d1a5358a2cf1b6e\
            0bfcf99f921530ec8e39356179eae45e42ba92aeaced825171e1e8b9af6d9c03e1327f44be087ef06530e69f66615261\
            eef54073ca11cf5858f0edfdfe15efeab349ef5d76988a3672fac47b0769447b
            """
        ))
        let serverPublicKey = BigUInt(bigEndian: bytes(
            """
            bd0c61512c692c0cb6d041fa01bb152d4916a1e77af46ae105393011baf38964dc46a0670dd125b95a981652236f99d9\
            b681cbf87837ec996c6da04453728610d0c6ddb58b318885d7d82c7f8deb75ce7bd4fbaa37089e6f9c6059f388838e7a\
            00030b331eb76840910440b1b27aaeaeeb4012b7d7665238a8e3fb004b117b58
            """
        ))

        @Test func multiplierAndPasswordKey() {
            #expect(SRP.multiplier(configuration).hex == "7556aa045aef2cdd07abaf0f665c3e818913186f")
            #expect(passwordKey.hex == "94b7555aabe9127cc58ccf4993db6cf84d16c124")
        }

        @Test func verifierAndPublicKey() {
            #expect(SRP.power(passwordKey, configuration).map(\.hex) == .success(
                """
                7e273de8696ffc4f4e337d05b4b375beb0dde1569e8fa00a9886d8129bada1f1822223ca1a605b530e379ba4729fdc59\
                f105b4787e5186f5c671085a1447b52a48cf1970b4fb6f8400bbf4cebfbb168152e08ab5ea53d15c1aff87b2b9da6e04\
                e058ad51cc72bfc9033b564e26480d78e955a5e29e7ab245db2be315e2099afb
                """
            ))
            #expect(SRP.power(privateKey, configuration) == .success(clientPublicKey))
        }

        @Test func scramblerAndSharedSecret() {
            let scrambler = SRP.scrambler(clientPublicKey: clientPublicKey, serverPublicKey: serverPublicKey, configuration)
            #expect(scrambler.hex == "ce38b9593487da98554ed47d70a7ae5f462ef019")
            let secret = SRP.clientSecret(
                serverPublicKey: serverPublicKey,
                privateKey: privateKey,
                passwordKey: passwordKey,
                scrambler: scrambler,
                configuration
            )
            #expect(secret.map(\.hex) == .success(
                """
                b0dc82babcf30674ae450c0287745e7990a3381f63b387aaf271a10d233861e359b48220f7c4693c9ae12b0a6f67809f\
                0876e2d013800d6c41bb59b6d5979b5c00a172b4a2a5903a0bdcaf8a709585eb2afafa8f3499b200210dcc1f10eb3394\
                3cd67fc88a2f39a4be5bec4ec0a3212dc346d7e474b29ede8a469ffeca686e5a
                """
            ))
        }
    }

#endif
