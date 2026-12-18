// SPDX-License-Identifier: Apache-2.0

#if CalxCryptoLive
    import BigInteger
    @testable import CalxCrypto
    import CalxCryptoLive
    import Testing

    /// The HomeKit Accessory Protocol specification's SRP test vectors (SHA-512, 3072-bit group),
    /// as homebridge's fast-srp-hap checks them.
    private enum HAPVector {
        static let privateKey = "60975527035cf2ad1989806f0407210bc81edc04e2762a56afd529ddda2d4393"
        static let salt = "beb25379d1a8581eb5a727673a2441ee"
        static let clientPublicKey = """
        fab6f5d2615d1e323512e7991cc37443f487da604ca8c9230fcb04e541dce6280b27ca4680b0374f179dc3bdc7553fe6\
        2459798c701ad864a91390a28c93b644adbf9c00745b942b79f9012a21b9b78782319d83a1f8362866fbd6f46bfc0ddb\
        2e1ab6e4b45a9906b82e37f05d6f97f6a3eb6e182079759c4f6847837b62321ac1b4fa68641fcb4bb98dd697a0c73641\
        385f4bab25b793584cc39fc8d48d4bd867a9a3c10f8ea12170268e34fe3bbe6ff89998d60da2f3e4283cbec1393d52af\
        724a57230c604e9fbce583d7613e6bffd67596ad121a8707eec46944957033686a155f644d5c5863b48f61bdbf19a53e\
        ab6dad0a186b8c152e5f5d8cad4b0ef8aa4ea5008834c3cd342e5e0f167ad04592cd8bd279639398ef9e114dfaaab919\
        e14e850989224ddd98576d79385d2210902e9f9b1f2d86cfa47ee244635465f71058421a0184be51dd10cc9d079e6f16\
        04e7aa9b7cf7883c7d4ce12b06ebe16081e23f27a231d18432d7d1bb55c28ae21ffcf005f57528d15a88881bb3bbb7fe
        """
        static let serverPublicKey = """
        40f57088a482d4c7733384fe0d301fddca9080ad7d4f6fdf09a01006c3cb6d562e41639ae8fa21de3b5dba7585b27558\
        9bdb279863c562807b2b99083cd1429cdbe89e25bfbd7e3cad3173b2e3c5a0b174da6d5391e6a06e465f037a40062548\
        39a56bf76da84b1c94e0ae208576156fe5c140a4ba4ffc9e38c3b07b88845fc6f7ddda93381fe0ca6084c4cd2d336e54\
        51c464ccb6ec65e7d16e548a273e826284af2559b6264274215960fff47bdd63d3aff064d6137af769661c9d4fee4738\
        2603c88eaa0980581d07758461b777e4356dda5835198b51feea308d70f75450b71675c08c7d8302fd7539dd1ff2a11c\
        b4258aa70d234436aa42b6a0615f3f915d55cc3b966b2716b36e4d1a06ce5e5d2ea3bee5a1270e8751da45b60b997b0f\
        fdb0f9962fee4f03bee780ba0a845b1d9271421783ae6601a61ea2e342e4f2e8bc935a409ead19f221bd1b74e2964dd1\
        9fc845f60efc09338b60b6b256d8cac889cca306cc370a0b18c8b886e95da0af5235fef4393020d2b7f3056904759042
        """
        static let clientProof = """
        5f7c14ab57ed0e94fd1d78c6b4dd09ed7e340b7e05d419a9fd760f6b35e523d1310777a1ae1d2826f596f3a85116cc45\
        7c7c964d4f44ded5559da818c88b617f
        """
        static let sessionKey = """
        5cbc219db052138ee1148c71cd4498963d682549ce91ca24f098468f06015beb6af245c2093f98c3651bca83ab8cab2b\
        580bbf02184fefdf26142f73df95ac50
        """
    }

    @Suite struct SRPHomeKitVectorTests {
        let configuration = SRPConfiguration(group: .rfc5054Group3072, encoding: .padded, hash: .sha512)

        @Test func clientMatchesHAPSpecVectors() throws {
            let client = try unwrap(SRPClient.make(
                configuration: configuration,
                username: Array("alice".utf8),
                password: Array("password123".utf8),
                privateKey: BigUInt(bigEndian: bytes(HAPVector.privateKey))
            ))
            #expect(SRP.padded(client.publicKey, in: configuration.group) == bytes(HAPVector.clientPublicKey))
            let proof = try unwrap(client.respond(salt: bytes(HAPVector.salt), serverPublicKey: bytes(HAPVector.serverPublicKey)))
            #expect(proof.publicKey == bytes(HAPVector.clientPublicKey))
            #expect(proof.proof == bytes(HAPVector.clientProof))
            #expect(proof.sessionKey == bytes(HAPVector.sessionKey))
            #expect(proof.verify(serverProof: proof.expectedServerProof) == .success(SRPSession(sessionKey: bytes(HAPVector.sessionKey))))
            #expect(proof.verify(serverProof: [UInt8](repeating: 0, count: 64)) == .failure(.serverProofMismatch))
        }

        /// No leading zero byte in `A`, `B` or `S` here, so Apple's encoding gives the same answer.
        @Test func appleEncodingAgreesWithoutLeadingZeros() throws {
            let apple = SRPConfiguration(group: .rfc5054Group3072, encoding: .appleHomeKit, hash: .sha512)
            let client = try unwrap(SRPClient.make(
                configuration: apple,
                username: Array("alice".utf8),
                password: Array("password123".utf8),
                privateKey: BigUInt(bigEndian: bytes(HAPVector.privateKey))
            ))
            let proof = try unwrap(client.respond(salt: bytes(HAPVector.salt), serverPublicKey: bytes(HAPVector.serverPublicKey)))
            #expect(proof.proof == bytes(HAPVector.clientProof))
        }
    }
#endif
