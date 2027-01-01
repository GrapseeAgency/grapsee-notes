// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotesCore",
    platforms: [.iOS(.v16), .macOS(.v11)],
    products: [.library(name: "NotesCore", targets: ["NotesCore"])],
    targets: [
        .systemLibrary(name: "CZlib", pkgConfig: "zlib"),
        .systemLibrary(name: "CSQLite", pkgConfig: "sqlite3"),
        .target(name: "NotesCore", dependencies: ["CZlib","CSQLite"], resources: [.process("Resources")]),
        .testTarget(name: "NotesCoreTests", dependencies: ["NotesCore"], resources: [.copy("ArtworkFixture")])
    ]
)
