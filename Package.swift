// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "TimelyCore",
    platforms: [.macOS("15.0")],
    products: [.library(name: "TimelyCore", targets: ["TimelyCore"])],
    targets: [.target(name: "TimelyCore"), .testTarget(name: "TimelyCoreTests", dependencies: ["TimelyCore"])]
)
