# ``CalxCryptoLive``

The live implementations of CalxCrypto's witnesses, over swift-crypto: CryptoKit on Apple platforms, BoringSSL elsewhere.

## Overview

Import this module only where the program keeps its side effects, and build each witness once:

```swift
import CalxCrypto
import CalxCryptoLive

struct World {
    let sha512 = Hash.sha512
    let hkdf = KeyDerivation.hkdfSHA512
    let aead = ChaCha20Poly1305()
    let ed25519 = Ed25519()
    let x25519 = X25519()
}
```

Everything else takes those values. The module is behind the `CalxCryptoLive` package trait; without it, it's empty and swift-crypto isn't resolved:

```swift
.package(url: "https://github.com/luizmb/SwiftCalx.git", from: "1.2.0", traits: ["CalxCryptoLive"])
```

### Platform notes

- HKDF (`KeyDerivation.hkdfSHA512`, `hkdfSHA256`, `hkdf(_:)`) needs macOS 11, iOS 14, tvOS 14 or watchOS 7 on Apple platforms, where swift-crypto hands it to CryptoKit.
- `Ed25519()` signs through CryptoKit on Apple platforms, which randomizes every signature; elsewhere signatures are RFC 8032's deterministic ones. Verify signatures; don't compare them.
