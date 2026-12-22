// swift-tools-version:5.9
import PackageDescription

// Motore della fototeca: logica pura, senza framework di Apple, così si verifica anche su Linux
// (`swift test`). SQLite e zlib sono quelli del sistema.
let package = Package(
    name: "Engine",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [.library(name: "PhotoEngine", targets: ["PhotoEngine"])],
    targets: [
        .target(name: "CSupport", linkerSettings: [.linkedLibrary("sqlite3"), .linkedLibrary("z")]),
        .target(name: "PhotoEngine", dependencies: ["CSupport"]),
        .testTarget(name: "PhotoEngineTests", dependencies: ["PhotoEngine"]),
    ]
)
