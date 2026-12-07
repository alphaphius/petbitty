// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Petbitty",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PetbittyCore", targets: ["PetbittyCore"]),
        .executable(name: "Petbitty", targets: ["Petbitty"])
    ],
    targets: [
        .target(name: "PetbittyCore", path: "Sources/Petbitty"),
        .executableTarget(name: "Petbitty", dependencies: ["PetbittyCore"], path: "Sources/PetbittyApp"),
        .testTarget(name: "PetbittyCoreTests", dependencies: ["PetbittyCore"], path: "Tests/PetbittyTests")
    ],
    swiftLanguageModes: [.v5]
)
