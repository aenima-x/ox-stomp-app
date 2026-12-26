// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "OxStompMac",
    platforms: [.macOS(.v14)],
    targets: [
        .target(name: "OxKit"),
        .executableTarget(name: "OxStomp", dependencies: ["OxKit"]),
        .executableTarget(name: "oxcheck", dependencies: ["OxKit"]),
    ]
)
