// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "SSHTunnel",
    platforms: [.macOS(.v13)],
    products: [.executable(name: "SSHTunnel", targets: ["SSHTunnel"])],
    targets: [.executableTarget(name: "SSHTunnel")]
)
