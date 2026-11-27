// swift-tools-version: 5.9
import PackageDescription

var products: [Product] = [.library(name: "BundleCore", targets: ["BundleCore"])]
var targets: [Target] = [
    .target(name: "BundleCore", resources: [.process("Resources")]),
    .testTarget(name: "BundleCoreTests", dependencies: ["BundleCore"])
]

#if os(macOS)
products.append(.executable(name: "EVEProfileStudio", targets: ["EVEProfileStudio"]))
targets.append(.executableTarget(name: "EVEProfileStudio", dependencies: ["BundleCore"]))
#endif

let package = Package(name: "EVEProfileStudio", defaultLocalization: "en", platforms: [.macOS(.v14)], products: products, targets: targets)
