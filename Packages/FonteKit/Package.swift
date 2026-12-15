// swift-tools-version: 6.0
// FonteKit : les règles de Fonte sans interface (1RM, progression, disques, catalogue).
// Compile aussi sous Linux : `swift test` dans ce dossier.
import PackageDescription

let package = Package(
    name: "FonteKit",
    defaultLocalization: "fr",
    platforms: [.iOS(.v18), .macOS(.v15), .watchOS(.v11)],
    products: [.library(name: "FonteKit", targets: ["FonteKit"])],
    targets: [
        .target(name: "FonteKit"),
        .testTarget(name: "FonteKitTests", dependencies: ["FonteKit"]),
    ]
)
