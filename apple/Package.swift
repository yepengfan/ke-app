// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Ke",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "KeCore", targets: ["KeCore"]),
        .library(name: "KeEventKit", targets: ["KeEventKit"]),
        .library(name: "KeUI", targets: ["KeUI"]),
    ],
    targets: [
        .target(name: "KeCore"),
        .target(name: "KeEventKit", dependencies: ["KeCore"]),
        .target(name: "KeLayout", dependencies: ["KeCore"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .target(name: "KeUI", dependencies: ["KeCore", "KeLayout"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        .testTarget(name: "KeCoreTests", dependencies: ["KeCore"]),
        .testTarget(name: "KeLayoutTests", dependencies: ["KeLayout"]),
        .testTarget(
            name: "KeMenuTests", dependencies: ["KeCore", "KeLayout", "KeUI"], swiftSettings: [.defaultIsolation(MainActor.self)]),
        // 同一套行为测试：这里跑内存实现，Xcode 里的 KeSystemTests 在模拟器里跑 EventKit 实现。
        .testTarget(name: "KeStoreContractTests", dependencies: ["KeCore"]),
    ]
)
