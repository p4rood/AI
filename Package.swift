// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "AlBayan",
    platforms: [.iOS(.v17)],
    products: [
        .library(name: "AlBayan", targets: ["AlBayan"])
    ],
    targets: [
        .target(name: "AlBayan")
    ]
)
