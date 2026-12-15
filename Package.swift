// swift-tools-version: 6.0
// L'app Fonte pour iPhone, compilée par xtool (`xtool dev`) : pas besoin de Xcode ni de Mac.
// Stockage : GRDB (SQLite). SwiftData ne compile pas hors de Xcode (ses macros sont propriétaires).
import PackageDescription

let package = Package(
    name: "Fonte",
    defaultLocalization: "fr",
    platforms: [.iOS(.v18), .macOS(.v15)],
    products: [
        // L'app.
        .library(name: "Fonte", targets: ["Fonte"]),
        // L'extension de widgets : la Live Activity du repos (aussi affichée sur l'Apple Watch).
        .library(name: "FonteWidgets", targets: ["FonteWidgets"]),
    ],
    dependencies: [
        .package(path: "Packages/FonteKit"),
        .package(url: "https://github.com/groue/GRDB.swift", from: "7.0.0"),
    ],
    targets: [
        .target(
            name: "Fonte",
            dependencies: ["FonteKit", .product(name: "GRDB", package: "GRDB.swift")],
            swiftSettings: [.swiftLanguageMode(.v5)]
        ),
        .target(
            name: "FonteWidgets",
            dependencies: ["FonteKit"],
            swiftSettings: [.swiftLanguageMode(.v5)],
            // Sans signature ad hoc de l'éditeur de liens, zsign (xtool 1.24) ne sait pas signer l'extension :
            // « Can't find free space of LoadCommands for CodeSignature ».
            linkerSettings: [.unsafeFlags(["-Xlinker", "-adhoc_codesign"])]
        ),
    ]
)
