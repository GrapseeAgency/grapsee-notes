// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "NotesCore",
    platforms: [.iOS(.v16)],
    products: [.library(name: "NotesCore", targets: ["NotesCore"])],
    targets: [
        .target(name: "NotesCore", resources: [.process("Resources")]),
        .testTarget(name: "NotesCoreTests", dependencies: ["NotesCore"])
    ]
)
