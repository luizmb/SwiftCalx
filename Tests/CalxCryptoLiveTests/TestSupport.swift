// SPDX-License-Identifier: Apache-2.0

#if CalxCryptoLive
    import DataStructure

    /// Hex text to bytes; test vectors only, so a non-hex digit counts as 0.
    func bytes(_ hex: String) -> [UInt8] {
        let nibbles = hex.utf8.map(nibble)
        let pairs: [Int] = Array(stride(from: 0, to: nibbles.count - 1, by: 2))
        return pairs.map { nibbles[$0] << 4 | nibbles[$0 + 1] }
    }

    private func nibble(_ digit: UInt8) -> UInt8 {
        switch digit {
        case UInt8(ascii: "0")...UInt8(ascii: "9"): digit - UInt8(ascii: "0")
        case UInt8(ascii: "a")...UInt8(ascii: "f"): digit - UInt8(ascii: "a") + 10
        case UInt8(ascii: "A")...UInt8(ascii: "F"): digit - UInt8(ascii: "A") + 10
        default: 0
        }
    }

    /// `result.get()` as a call, so a multi-line `make(…)` needs no trailing `.get()` chain.
    func unwrap<Success, Failure: Error>(_ result: Result<Success, Failure>) throws(Failure) -> Success {
        try result.get()
    }

    /// FP's seedable generator, for the whole test target, so random tests repeat. Importing
    /// `DataStructure` only here keeps its operator overloads out of the other files.
    typealias SplitMix64 = DataStructure.SplitMix64

#endif
