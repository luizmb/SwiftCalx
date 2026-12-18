# ``CalxCrypto``

SRP-6a in pure Swift, and a contract for the cryptography around it: every primitive is a protocol witness you inject, so nothing here calls a cryptography library, draws randomness, or reads ambient state.

## Overview

swift-crypto has everything HomeKit-style pairing needs except SRP-6a. This module adds an SRP-6a client built on SwiftCalx's `BigInteger` and `Modular`, and defines the primitives pairing uses as witnesses: ``Hash``, ``KeyDerivation``, ``ChaCha20Poly1305``, ``Ed25519`` and ``X25519``. Each is a struct of its operations, treated like a location service: your code works against it, the program's edge builds the live one, tests inject their own.

The live witnesses, over swift-crypto, are in the `CalxCryptoLive` module, behind the `CalxCryptoLive` package trait. Import it only where `World` is built:

```swift
.package(url: "https://github.com/luizmb/SwiftCalx.git", from: "1.1.1", traits: ["CalxCryptoLive"])

struct World {
    let sha512 = Hash.sha512
    let aead = ChaCha20Poly1305()
    let ed25519 = Ed25519()
    let x25519 = X25519()
}
```

### An SRP exchange

```swift
let session = SRPClient.make(
    configuration: .homeKit(sha512: world.sha512),
    username: Array("Pair-Setup".utf8),
    password: Array(setupCode.utf8),
    privateKey: a
)
.flatMap { $0.respond(salt: s, serverPublicKey: b) }
.flatMap { $0.verify(serverProof: m2) }
```

Implementations disagree on leading zero bytes in three places, so pick the ``SRPEncoding`` your peer uses: ``SRPEncoding/appleHomeKit`` for Apple's accessories, ``SRPEncoding/padded`` for homebridge's fast-srp-hap.

### Why witnesses

Not every operation is a function. On Apple platforms swift-crypto's Ed25519 signing adds randomness of its own, with no way to supply a generator. As a witness, it's a dependency the program's edge owns, never a hidden global; tests pass their own with ``Ed25519/init(verifyingKey:sign:isValid:)``.

### Timing

Not constant-time beyond what the injected implementations give: SRP's big-integer arithmetic takes time that depends on the values. The server-proof comparison is constant-time.

## Topics

### SRP-6a

- ``SRPClient``
- ``SRPClientProof``
- ``SRPSession``
- ``SRPConfiguration``
- ``SRPGroup``
- ``SRPEncoding``
- ``SRP``
- ``SRPError``
- ``SRPField``

### Authenticated encryption

- ``ChaCha20Poly1305``
- ``AEADKey``
- ``AEADNonce``
- ``AEADError``

### Key derivation

- ``KeyDerivation``
- ``HKDFParameters``
- ``KeyDerivationError``

### Signatures and key agreement

- ``Ed25519``
- ``Ed25519SigningKey``
- ``Ed25519VerifyingKey``
- ``SignatureError``
- ``X25519``
- ``X25519PrivateKey``
- ``KeyAgreementError``

### Hashing

- ``Hash``

### Joining errors

- ``CalxCryptoError``
