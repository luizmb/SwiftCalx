// SPDX-License-Identifier: Apache-2.0

import DataStructure

/// FP's seedable generator, for the whole test target. Importing `DataStructure` only here keeps
/// its operator overloads out of the arithmetic-heavy test files.
typealias SplitMix64 = DataStructure.SplitMix64
