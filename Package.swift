// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "DNSmartPrint",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "DNSmartPrint", targets: ["DNSmartPrint"])],
    targets: [
        .executableTarget(name: "DNSmartPrint", path: "DNSmartPrint"),
        .testTarget(name: "DNSmartPrintTests", dependencies: ["DNSmartPrint"], path: "Tests/DNSmartPrintTests")
    ]
)
