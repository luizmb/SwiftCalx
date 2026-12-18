// SPDX-License-Identifier: Apache-2.0

import CoreFP

// FP's numeric monoids, as `Int` has them. `NumericMonoid<T>` is generic, so `Sum` and `Product`
// work for any `Numeric` type; these aliases give the big integers the same spelling as `Int`:
//
//     mconcat(values.map(BigUInt.Monoids.Sum.init)).rawValue      // Σ values
//     mconcat(values.map(BigInt.Monoids.Product.init)).rawValue   // Π values
//
// `Min` and `Max` need a bound for their identity. `BigUInt` has a least value, 0, so it gets
// `Monoids.Max` (identity 0); it has no greatest one, so no `Monoids.Min`. `BigInt` is unbounded
// both ways: use FP's `Min<T>` / `Max<T>` semigroups, or wrap them in `Optional` for a monoid.

extension BigUInt: HasMin {
    /// FP's numeric monoids over `BigUInt`: `Sum` (identity 0), `Product` (identity 1) and
    /// `Max` (identity 0).
    public typealias Monoids = NumericMonoid<BigUInt>

    /// The least natural number, 0: the identity of `Monoids.Max`.
    public static var min: BigUInt { .zero }
}

public extension BigInt {
    /// FP's numeric monoids over `BigInt`: `Sum` (identity 0) and `Product` (identity 1).
    typealias Monoids = NumericMonoid<BigInt>
}
