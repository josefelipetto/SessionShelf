// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "SessionShelf",
    defaultLocalization: "en",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SessionShelf", targets: ["SessionShelf"]),
        .executable(name: "ShelfChecks", targets: ["ShelfChecks"])
    ],
    targets: [
        .target(name: "ShelfCore", resources: [.process("Resources")],
                linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "SessionShelf", dependencies: ["ShelfCore"]),
        .executableTarget(name: "ShelfChecks", dependencies: ["ShelfCore"], path: "Tests/ShelfCoreTests")
    ]
)
