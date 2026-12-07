// swift-tools-version: 5.9
import PackageDescription

/// Swift package containing the reusable logic + UI modules of the iOS port.
/// The runnable iOS app is generated from `project.yml` (XcodeGen) because
/// SwiftPM does not produce iOS app bundles. This package exists so the
/// networking / state / model layers can be unit-tested with `swift test`.
let package = Package(
    name: "MyDouyinTV",
    platforms: [.iOS(.v16), .macCatalyst(.v16)],
    products: [
        .library(name: "MyDouyinTVCore", targets: ["MyDouyinTVCore"]),
        .library(name: "MyDouyinTVAppState", targets: ["MyDouyinTVAppState"]),
        .library(name: "MyDouyinTVUI", targets: ["MyDouyinTVUI"]),
    ],
    targets: [
        .target(name: "MyDouyinTVCore", path: "Sources/Core"),
        .target(name: "MyDouyinTVAppState", dependencies: ["MyDouyinTVCore"], path: "Sources/App"),
        .target(name: "MyDouyinTVUI", dependencies: ["MyDouyinTVCore", "MyDouyinTVAppState"], path: "Sources/UI"),
    ]
)
