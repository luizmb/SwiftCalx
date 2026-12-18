// swift-tools-version: 6.3

import PackageDescription

let customOperator: [Target] = [
    .target(
        name: "MathOperators",
        dependencies: [
            "Math",
            .product(name: "CoreFPOperators", package: "FP")
        ]
    )
]

let calculus: [Target] = [
    .target(name: "RungeKutta", dependencies: ["Calculus"]),
    .target(
        name: "Calculus",
        dependencies: [
            "Math",
            .product(name: "CoreFP", package: "FP")
        ]
    ),
    .target(
        name: "Math",
        dependencies: [
            "RealNumber",
            .product(name: "CoreFP", package: "FP")
        ]
    ),
    .target(name: "RealNumber")
]

let integers: [Target] = [
    .target(
        name: "Modular",
        dependencies: [
            "BigInteger",
            .product(name: "CoreFP", package: "FP"),
            .product(name: "DataStructure", package: "FP")
        ]
    ),
    .target(
        name: "BigInteger",
        dependencies: ["IntegerNumber", .product(name: "CoreFP", package: "FP"), .product(name: "DataStructure", package: "FP")]
    ),
    .target(name: "IntegerNumber")
]

let package = Package(
    name: "SwiftCalx",
    platforms: [
        .macOS(.v10_15),
        .iOS(.v13),
        .tvOS(.v13),
        .watchOS(.v6)
    ],
    products: [
        .library(name: "Math", targets: ["Math", "MathOperators"]),
        .library(name: "MathNoOperators", targets: ["Math"]),
        .library(name: "Calculus", targets: ["Calculus", "MathOperators"]),
        .library(name: "CalculusNoOperators", targets: ["Calculus"]),
        .library(name: "RungeKutta", targets: ["RungeKutta", "MathOperators"]),
        .library(name: "BigInteger", targets: ["BigInteger", "IntegerNumber"]),
        .library(name: "Modular", targets: ["Modular", "BigInteger", "IntegerNumber"]),
        .library(name: "SwiftCalx", targets: ["SwiftCalx"])
    ],
    dependencies: [
        .package(url: "https://github.com/luizmb/FP.git", from: "3.0.0"),
        .package(url: "https://github.com/swiftlang/swift-docc-plugin", from: "1.4.0")
    ],
    targets: customOperator + calculus + integers + [
        .target(name: "SwiftCalx", dependencies: ["RungeKutta", "MathOperators", "Modular"]),
        .testTarget(name: "IntegerNumberTests", dependencies: ["IntegerNumber", .product(name: "DataStructure", package: "FP")]),
        .testTarget(
            name: "BigIntegerTests",
            dependencies: ["BigInteger", .product(name: "CoreFP", package: "FP"), .product(name: "DataStructure", package: "FP")]
        ),
        .testTarget(
            name: "ModularTests",
            dependencies: ["Modular", .product(name: "CoreFP", package: "FP"), .product(name: "DataStructure", package: "FP")]
        ),
        .testTarget(name: "CalculusTests", dependencies: ["Calculus", "MathOperators"]),
        .testTarget(name: "MathOperatorsTests", dependencies: ["MathOperators"]),
        .testTarget(name: "MathTests", dependencies: ["Math", "MathOperators"]),
        .testTarget(name: "RealNumberTests", dependencies: ["RealNumber"]),
        .testTarget(name: "RungeKuttaTests", dependencies: ["RungeKutta", .product(name: "DataStructure", package: "FP")])
    ]
)
