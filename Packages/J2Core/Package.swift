// swift-tools-version:5.10
import PackageDescription

let package = Package(
    name: "J2Core",
    platforms: [.iOS(.v17), .macOS(.v14)],
    products: [
        .library(name: "J2Core", targets: ["J2Core"])
    ],
    targets: [
        .target(name: "J2Core"),
        .testTarget(name: "J2CoreTests", dependencies: ["J2Core"])
    ]
)
