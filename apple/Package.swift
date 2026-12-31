// swift-tools-version: 6.2

import PackageDescription

let package = Package(
    name: "Ke",
    defaultLocalization: "zh-Hans",
    platforms: [.macOS(.v26), .iOS(.v26)],
    products: [
        .library(name: "KeCore", targets: ["KeCore"]),
    ],
    targets: [
        .target(name: "KeCore"),
        .testTarget(name: "KeCoreTests", dependencies: ["KeCore"]),
        // 同一套行为测试：这里跑内存实现，Xcode 里的 KeSystemTests 在模拟器里跑 EventKit 实现。
        .testTarget(name: "KeStoreContractTests", dependencies: ["KeCore"]),
    ]
)
