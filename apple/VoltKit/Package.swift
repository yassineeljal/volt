// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "VoltKit",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "VoltCrypto", targets: ["VoltCrypto"]),
        .library(name: "VoltVault", targets: ["VoltVault"]),
        .library(name: "VoltSync", targets: ["VoltSync"]),
        .library(name: "VoltTools", targets: ["VoltTools"]),
        .library(name: "VoltAppCore", targets: ["VoltAppCore"]),
    ],
    dependencies: [
        .package(url: "https://github.com/jedisct1/swift-sodium.git", exact: "0.12.0")
    ],
    targets: [
        .target(
            name: "VoltCrypto",
            dependencies: [.product(name: "Clibsodium", package: "swift-sodium")]
        ),
        .target(name: "VoltVault", dependencies: ["VoltCrypto"]),
        .target(name: "VoltSync", dependencies: ["VoltVault"]),
        .target(name: "VoltTools", resources: [.copy("Resources/eff-large-wordlist.txt")]),
        .target(name: "VoltAppCore", dependencies: ["VoltCrypto", "VoltVault", "VoltTools"]),
        .testTarget(
            name: "VoltCryptoTests",
            dependencies: ["VoltCrypto"],
            resources: [.copy("Resources")]
        ),
        .testTarget(name: "VoltVaultTests", dependencies: ["VoltVault", "VoltCrypto"]),
        .testTarget(name: "VoltToolsTests", dependencies: ["VoltTools"]),
        .testTarget(name: "VoltAppCoreTests", dependencies: ["VoltAppCore"]),
    ],
    swiftLanguageModes: [.v6]
)
