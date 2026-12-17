// SPDX-License-Identifier: Apache-2.0

extension BigInt: CustomStringConvertible, LosslessStringConvertible {
    /// Decimal digits, with a leading `-` when negative.
    public var description: String { string(radix: 10) }

    /// Parses decimal digits, with an optional leading `+` or `-`.
    public init?(_ description: String) {
        self.init(description, radix: 10)
    }

    /// Parses digits in `radix` (2…36), with an optional leading `+` or `-`.
    public init?<Text: StringProtocol>(_ text: Text, radix: Int) {
        let negative = text.utf8.first == UInt8(ascii: "-")
        let digits = negative ? text.dropFirst() : text[...]
        guard !digits.hasPrefix("+") || !negative, let magnitude = BigUInt(digits, radix: radix) else { return nil }
        self.init(isNegative: negative, magnitude: magnitude)
    }

    /// The value written in `radix` (2…36), with a leading `-` when negative.
    public func string(radix: Int = 10, uppercase: Bool = false) -> String {
        (isNegative ? "-" : "") + magnitude.string(radix: radix, uppercase: uppercase)
    }
}

extension BigInt: Codable {
    /// Decodes a decimal string, optionally signed.
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = BigInt(text) else {
            throw DecodingError.dataCorruptedError(in: container, debugDescription: "Not a decimal integer: \(text)")
        }
        self = value
    }

    /// Encodes as a decimal string.
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(description)
    }
}
