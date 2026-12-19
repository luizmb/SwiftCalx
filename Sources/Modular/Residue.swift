// SPDX-License-Identifier: Apache-2.0

import BigInteger
import CoreFP
import DataStructure

/// An element of ℤ/Nℤ, held in Montgomery form for one ``MontgomeryContext``.
///
/// A residue means nothing without its modulus, so the modulus isn't stored in it: every
/// operation takes the context, either as a direct argument (`context.multiply(a, b)`) or as
/// the environment of a `Reader` built by the static functions here. Mixing residues from two
/// contexts gives a meaningless answer, not a crash.
///
/// ```swift
/// let shared = Residue.lift(g).flatMap { Residue.power($0, secret) }.flatMap(Residue.value)
/// shared.run(context)    // g^secret mod N
/// ```
///
/// Addition makes ℤ/Nℤ a group (``negate(_:)`` gives the inverse) and multiplication a monoid;
/// ``Sum`` and ``Product`` are those monoids, folded with `mconcat`. When `N` is prime every
/// non-zero residue has an ``inverse(_:)``, so the non-zero residues form a multiplicative group.
public struct Residue: Sendable, Hashable {
    let limbs: [UInt]
}

// MARK: - Reader forms: the modulus as the environment

public extension Residue {
    /// `value mod N`, for the `N` supplied when the reader runs.
    static func lift(_ value: BigUInt) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.residue(value) }
    }

    /// The ordinary value of `residue`, in `0 ..< N`.
    static func value(_ residue: Residue) -> Reader<MontgomeryContext, BigUInt> {
        Reader { $0.value(of: residue) }
    }

    /// `a + b mod N`.
    static func add(_ lhs: Residue, _ rhs: Residue) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.add(lhs, rhs) }
    }

    /// `a − b mod N`.
    static func subtract(_ lhs: Residue, _ rhs: Residue) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.subtract(lhs, rhs) }
    }

    /// `−a mod N`.
    static func negate(_ residue: Residue) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.negate(residue) }
    }

    /// `a · b mod N`.
    static func multiply(_ lhs: Residue, _ rhs: Residue) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.multiply(lhs, rhs) }
    }

    /// `a^exponent mod N`.
    static func power(_ base: Residue, _ exponent: BigUInt) -> Reader<MontgomeryContext, Residue> {
        Reader { $0.power(base, exponent) }
    }

    /// `a⁻¹ mod N`, or ``ModularError/notInvertible``: a `ReaderTResult`, so a computation that
    /// needs an inverse stops at the first residue without one. Lift the infallible readers
    /// into it with `liftOuter`.
    static func inverse(_ residue: Residue) -> ReaderTResult<MontgomeryContext, ModularError, Residue> {
        ReaderTResult { $0.inverse(residue) }
    }
}

public extension BigUInt {
    /// `self^exponent mod N`, for the `N` supplied when the reader runs.
    ///
    /// ```swift
    /// let publicKey = g.modPow(secret)      // Reader<MontgomeryContext, BigUInt>
    /// publicKey.run(context)
    /// ```
    func modPow(_ exponent: BigUInt) -> Reader<MontgomeryContext, BigUInt> {
        Reader { $0.power(self, exponent) }
    }
}

// MARK: - Monoids

public extension Residue {
    /// Residues under addition mod N, as readers of the modulus.
    ///
    /// The identity (zero) and `combine` both need `N`, which a `Monoid`'s `static var identity`
    /// can't be given. So the monoid is over `Reader<MontgomeryContext, Residue>`: `combine`
    /// runs both readers on the same context and adds, and `identity` reads `0`. Fold with
    /// `mconcat`, then run once with the modulus:
    ///
    /// ```swift
    /// mconcat(values.map { Residue.Sum(Residue.lift($0)) }).reader.run(context)
    /// ```
    struct Sum: Monoid {
        /// The residue still waiting for its modulus.
        public let reader: Reader<MontgomeryContext, Residue>

        /// Wraps a reader.
        public init(_ reader: Reader<MontgomeryContext, Residue>) {
            self.reader = reader
        }

        public static func combine(_ lhs: Sum, _ rhs: Sum) -> Sum {
            Sum(Reader { context in context.add(lhs.reader.run(context), rhs.reader.run(context)) })
        }

        public static var identity: Sum {
            Sum(Reader { context in context.subtract(context.one, context.one) })
        }
    }

    /// Residues under multiplication mod N, as readers of the modulus. See ``Sum`` for why
    /// it wraps a `Reader`; the identity is `1`.
    struct Product: Monoid {
        /// The residue still waiting for its modulus.
        public let reader: Reader<MontgomeryContext, Residue>

        /// Wraps a reader.
        public init(_ reader: Reader<MontgomeryContext, Residue>) {
            self.reader = reader
        }

        public static func combine(_ lhs: Product, _ rhs: Product) -> Product {
            Product(Reader { context in context.multiply(lhs.reader.run(context), rhs.reader.run(context)) })
        }

        public static var identity: Product {
            Product(Reader(\.one))
        }
    }
}
