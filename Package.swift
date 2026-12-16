// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "FilmDragon",
    platforms: [.macOS(.v15)],
    products: [
        .executable(name: "FilmDragon", targets: ["FilmDragon"]),
        .executable(name: "DragonCheck", targets: ["DragonCheck"])
    ],
    targets: [
        .target(name: "FilmCore", resources: [.copy("Tables")]),
        .target(name: "LiteModel", dependencies: ["FilmCore"]),
        .testTarget(name: "LiteModelTests", dependencies: ["LiteModel", "FilmCore"]),
        .executableTarget(name: "FilmDragon", dependencies: ["FilmCore"]),
        .executableTarget(name: "DragonCheck", dependencies: ["FilmCore"], path: "Checks"),
        .testTarget(name: "FilmDragonTests", dependencies: ["FilmDragon", "FilmCore"])
    ],
    swiftLanguageModes: [.v5]
)
