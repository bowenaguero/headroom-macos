// swift-tools-version:5.9
// SPDX-License-Identifier: MIT
//
// HeadroomCore holds everything that does not need AppKit or SwiftUI, so it
// builds and tests on Linux too. The menu bar app itself only builds on macOS.

import PackageDescription

var targets: [Target] = [
    .target(name: "HeadroomCore", path: "Sources/HeadroomCore"),
    .testTarget(name: "HeadroomCoreTests", dependencies: ["HeadroomCore"], path: "Tests/HeadroomCoreTests"),
]
var products: [Product] = [
    .library(name: "HeadroomCore", targets: ["HeadroomCore"]),
]

#if os(macOS)
targets.append(.executableTarget(name: "Headroom", dependencies: ["HeadroomCore"], path: "Sources/Headroom"))
products.append(.executable(name: "Headroom", targets: ["Headroom"]))
#endif

let package = Package(
    name: "Headroom",
    platforms: [.macOS(.v13)],
    products: products,
    targets: targets
)
