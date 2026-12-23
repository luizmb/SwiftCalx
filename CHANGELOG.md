# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Breaking
- Requires FP 4.1.0 (was 3.0.0). FP types appear in SwiftCalx's public API, so apps move to FP 4
  with it, and FP's renames reach code that runs SwiftCalx's readers and generators:
  `Reader.runReader` is `run`, `Stateful.runStateful(_:)` is `run(_:)` (returning
  `(value:, state:)`), and running a `Gen` in place is `runInPlace(&generator)` (`eval(_:)` when
  the generator isn't needed afterwards).
- `CalxCrypto`'s environment and state forms are FP transformer stacks. They chain with
  `flatMap` / `>>-` and stop at the first failure, and `run` still returns the same `Result`:
  - `Ed25519.signing` / `verifying` / `derivingVerifyingKey` return
    `ReaderTResult<Ed25519, SignatureError, …>` (were `Reader<Ed25519, Result<…, SignatureError>>`);
  - `X25519.sharedSecret(with:)` returns `ReaderTResult<X25519PrivateKey, KeyAgreementError, [UInt8]>`;
  - `KeyDerivation.deriving(_:)` returns `ReaderTResult<HKDFParameters, KeyDerivationError, [UInt8]>`;
  - `ChaCha20Poly1305.sealFrame` / `openFrame` / `sealFrames` / `openFrames` return
    `StatefulTResult<UInt64, AEADError, …>` (were `Stateful<UInt64, Result<…, AEADError>>`). A
    chain of frames leaves the count just past the frame that failed.
- `Residue.inverse(_:)` returns `ReaderTResult<MontgomeryContext, ModularError, Residue>` (was
  `Reader<MontgomeryContext, Result<Residue, ModularError>>`); lift the infallible residue readers
  into it with `liftOuter`.

### Added
- `BigInteger` codecs, FP `Codec`s that parse and print with one value:
  `BigUInt.textCodec(radix:uppercase:)` / `BigInt.textCodec(radix:uppercase:)` (digits, an
  optional `-`), `BigUInt.bigEndianCodec(byteCount:)` / `littleEndianCodec(byteCount:)` (fixed
  width, zero-padded) and `BigUInt.bigEndianCodec` (the remaining bytes, bounded by `isolate` /
  `lengthPrefixed(by:)`). Failures are `ParseError`s; round-trip laws tested. Locale-independent.

### Changed
- SRP's hash inputs (`k`, `x`, `u`, `K`, `M1`, `M2`) are written by FP classic printers, composed
  with `product`, `combine` and `mconcat`, each into one buffer. `SRPConfiguration` builds them
  once. Same bytes; one HomeKit exchange allocates 750 times, about what it did with plain array
  concatenation (799 with FP 4.0.0, before FP's printers wrote in place). Wall time unchanged.

## [1.2.0] - 2026-12-18

### Added
- `IntegerNumber` target and the `ℤ` protocol (typealias `Integer`): the integer ring, beside
  `ℝ` but not conforming to it (integer division isn't closed; no NaN, epsilon, `eⁿ` or `√`).
  `divided(by:)` and `euclideanDivided(by:)` return `Result<QuotientAndRemainder, IntegerDivisionError>`
  (`.divisionByZero`, `.overflow` for `min / -1`); `gcd(_:)` returns a magnitude; signed types get
  `extendedGCD(_:)` (`BezoutIdentity`). `Int`, `UInt` and the fixed-width types conform.
- `BigInteger` product: arbitrary-precision `BigUInt` (`UnsignedInteger`) and `BigInt`
  (`SignedInteger`), both `ℤ`, `Hashable`, `Codable` (decimal string), `LosslessStringConvertible`,
  `Sendable`. Schoolbook multiplication below 96 limbs and Karatsuba above (measured crossover),
  Knuth's Algorithm D for division. Radix 2–36 text, `hex`, big/little-endian bytes with
  `bigEndianBytes(width:)` padding (`BigIntegerError.doesNotFit`), and random values only from an
  injected generator: FP `Gen`s (`Gen.bigUInt(bitCount:)`, `bigUInt(below:)`, `bigUInt(in:)`,
  `bigInt(in:)`, over closed or half-open ranges) or the matching `random(…, using:)`. FP's numeric
  monoids under `Int`'s spelling: `BigUInt.Monoids` / `BigInt.Monoids` (`Sum`, `Product`; `BigUInt`
  is `HasMin` with `min == 0`, so it also has `Max`). Nothing traps: `BigUInt` subtraction below zero gives `0` (`subtractingChecked(_:)`
  returns a `Result`), and `x / 0 == 0`, `x % 0 == x`.
- `Modular` product: `MontgomeryContext` (one per odd modulus; `.evenModulus` / `.zeroModulus`
  otherwise), `Residue` with `add`, `subtract`, `negate`, `multiply`, sliding-window `power` and
  `inverse`, each also a `Reader<MontgomeryContext, …>` so the modulus is injected once;
  `Residue.Sum` / `Residue.Product` monoids over those readers; `BigUInt.modPow(_:)`,
  `power(_:modulo:)` (any non-zero modulus), `inverse(modulo:)` (binary extended Euclid in place
  for odd moduli: 1.3 ms and 3 allocations at 3072 bits) and Miller–Rabin
  `isProbablePrime(witnesses:)` / `isProbablePrime(rounds:)` (a `Gen`) / `isProbablePrime(rounds:using:)`. A 3072-bit `modPow` takes about
  18 ms in release on x86_64 and allocates 9 times, whatever the exponent's length (`BenchmarkSuite`'s new `BigIntegerBenchmarks`). Not constant-time; the docs say where that matters.
- The `SwiftCalx` umbrella re-exports `IntegerNumber`, `BigInteger` and `Modular`.
- `CalxCrypto` product: SRP-6a, and a contract for the cryptography pairing needs, with no
  cryptography library. Every primitive is a protocol witness (a struct of its operations), injected
  like a location service: `Hash` (digest, fold over chunks), `KeyDerivation` (HKDF; `Reader` over
  `HKDFParameters`), `ChaCha20Poly1305` (seal/open, Kleisli `sealing`/`opening`,
  `sealFrames`/`openFrames` over a `Stateful` counter), `Ed25519` (`Reader<Ed25519, …>` forms) and
  `X25519`, plus pure keys, nonces (`AEADNonce.counter`, `label`, `next`), specific errors and
  `CalxCryptoError` to join them. Not re-exported by the umbrella.
  - SRP-6a client (`SRPClient` → `SRPClientProof` → `SRPSession`), pure: the private value is
    injected, each step returns `Result<…, SRPError>`, and the RFC 5054 aborts (`B ≡ 0`, `u = 0`)
    and the `M2` check are cases. Group, `Hash` and `SRPEncoding` are parameters;
    `.homeKit(sha512:)` is the 3072-bit group with Apple's ADK encoding, `.padded` the fast-srp-hap
    one. The formulas are public in `SRP`. Tested against RFC 5054 Appendix B (SHA-1), the HomeKit
    specification's SHA-512 vectors, both encodings where they differ, and a test-only server. One
    exchange: 12 ms.
- `CalxCryptoLive` product, behind the new `CalxCryptoLive` package trait (the only path to the new
  swift-crypto dependency, `3.0.0 ..< 6.0.0`; without the trait swift-crypto isn't fetched and the
  module is empty): the live witnesses for the program's edge. `Hash.sha512` / `sha384` / `sha256` /
  `insecureSHA1`, `KeyDerivation.hkdfSHA512` / `hkdfSHA256` (macOS 11+ on Apple platforms),
  `ChaCha20Poly1305()`, `Ed25519()` (randomized by CryptoKit on Apple platforms, deterministic
  elsewhere) and `X25519()`.

### Fixed
- A stopped RK45 integration kept what it had computed only to throw it away. `RungeKutta45.Failure`
  now carries it: `.stepLimit(reached:steps:partial:)` / `.stepUnderflow(at:step:partial:)`, with
  `reachedTime`, `partial` and `mapPartial(_:)`. `trajectory(at:…)` fails with the states for the
  leading output times up to the stop (`Failure<[State]>`), `denseSegments(…)` with the segments it
  accepted (`Failure<[Segment<State>]>`). Callers that match the cases add the `partial` binding.

## [1.1.0] - 2026-10-16

### Added
- `RungeKutta4.propagator(of:step:)` and `RungeKutta4.linearTrajectory(of:from:step:stepsPerSample:count:)`:
  RK4 on a linear, time-invariant system `dy/dt = A·y` as its propagator
  `P = I + hA + … + (hA)⁴/24`, raised once to the steps between samples and walked with one
  matrix-vector product per sample. Same method and truncation error as stepping it (tests pin
  it to `trajectory` on random compartment-like systems).
- `Matrix.raised(to:)`: integer power by repeated squaring, alternating buffers.
- `RungeKutta45.Failure` (`.stepLimit(reached:steps:)`, `.stepUnderflow(at:step:)`).

### Changed (breaking)
- `RungeKutta45.trajectory(at:…)` returns `Result<[State], RungeKutta45.Failure>` and
  `denseSegments(…)` returns `Result<[Segment<State>], RungeKutta45.Failure>`. They used to stop
  silently when `maxIterations` ran out (or the step fell below `minStep`) and answer every later
  output time with the last state reached: on a stiff 19-compartment model over 1 000 days the
  default budget ran out at day 836 and the last 165 days were a flat copy, 2.9e-4 off at a
  requested tolerance of 1e-10. Callers add `.get()` or switch on the result. The integration
  runs to `max(outputTimes)` (was `outputTimes.last`), as documented.

## [1.0.0] - 2026-10-15

### Added
- `VectorState.add(_:scaledBy:)`: `self = self + scalar * other` in place. Default implementation
  through the operators, so existing conformers keep compiling; `Array` and `AcceleratedVector`
  write into their buffer.
- `Matrix.multiply(_:_:into:)`: matrix product into a reused buffer.
- Matrix optics: `Matrix.each`, `Matrix.diagonal` (`Traversal`), `Matrix.entry(row:column:)`
  (`AffineTraversal`). Writes go into the buffer in place.
- `BenchmarkSuite/`: package-benchmark suite for the matrix and ODE hot paths.
- `RungeKutta4.calculateNextStateMut` / `calculateNextPointMut`: `reduce(into:)`-shaped twins
  of the trajectory appenders, linear over a run. The pure ones stay and take the trajectory
  `consuming`, so a handed-over trajectory is appended to without a copy.
- Optics: `Matrix.row(_:)`, `Matrix.column(_:)`, `AcceleratedVector.each`, `AcceleratedVector.ix(_:)`.
- `AcceleratedVector.reduce(into:_:)`.

### Changed
- Requires FP 3.0.0 (`from: "3.0.0"`).
- Hot generic code (`Matrix` arithmetic, `VectorState` for `Array`, RK4 / RK45 / Hermite,
  `SimpsonWeightedAverage`) is `@inlinable` buffer loops: specialised in the caller's module,
  no allocation per element. Results are bit-for-bit the same formulas (tests pin them).
- Generic callers of `Matrix` `*` and `apply(to:)` (`⋅`, `Matrix.Product`, `squared(times:)`,
  `actions(on:count:)`) reach BLAS for `Double` / `Float` on Apple. BLAS sums in its own
  order, so those results can differ from 0.6 in the last bits.
- `+=`, `-=`, `*=` (scalar) on `Matrix` and `AcceleratedVector` write in place.
- `squared(times:)` and `Taylor.exponential` alternate two buffers instead of allocating per step.
- `RungeKutta4.trajectory` appends in place (was O(n²) through `calculateNextState`).
- `AcceleratedVector` `liftA2`, `apply`, `seqLeft`, `seqRight`, `cartesian`, `concat`, `join`
  build their result in one allocation (no inner array per element).
- `Matrix.with(row:column:value:)` and `AcceleratedVector.combine` take the value `consuming`:
  a temporary or `consume x` is written into without a copy.
- `Matrix.identity` fills the diagonal of a zero matrix instead of computing every entry.

### Fixed
- Accelerate `Matrix` `+` / `-` (`Double`, `Float`), `AcceleratedVector` `+` / `-` and the
  `AcceleratedVector` `⋅` dot product read past the shorter operand when lengths differed;
  they now stop at the shorter one, like the Swift path.
- In-place `+=`, `-=` and `add(_:scaledBy:)` keep the shorter length, like `+` and `-`.

## [0.4.0] - 2026-07-05

### Changed
- CI: Linux now builds on the official `swift:6.3` container.

## [0.3.0] - 2026-05-23

### Added
- `AcceleratedVector` — hardware-accelerated vector state (Accelerate/vDSP) with a pure,
  non-throwing Collection / Functor / Monad / Foldable / Cartesian surface.
- Hardware-accelerated `Matrix` operations via Accelerate.
- RK45: `[Double]`-specialised trajectory with vDSP fused stage combination.

### Changed
- Renamed `Vector` → `AcceleratedVector`; moved `Monoid` conformance into the struct file.

## [0.2.0] - 2026-05-22

- Initial public release: ODE solvers (Runge–Kutta), numerical derivatives, matrix arithmetic,
  real-number protocol (`ℝ`), and vector states, built on `FP`.

[Unreleased]: https://github.com/luizmb/SwiftCalx/compare/v1.2.0...main
[1.2.0]: https://github.com/luizmb/SwiftCalx/compare/v1.1.1...v1.2.0
[0.4.0]: https://github.com/luizmb/SwiftCalx/compare/v0.3.0...v0.4.0
[0.3.0]: https://github.com/luizmb/SwiftCalx/compare/v0.2.0...v0.3.0
[0.2.0]: https://github.com/luizmb/SwiftCalx/releases/tag/v0.2.0
