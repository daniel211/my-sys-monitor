// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SysMon",
    platforms: [.macOS(.v14)],
    products: [
        .executable(name: "SysMon", targets: ["SysMon"]),
    ],
    targets: [
        // Logic thuần (đọc số liệu, theo dõi CI, cảnh báo) — không phụ thuộc SwiftUI, test được.
        .target(name: "SysMonCore"),
        // App menu bar: SwiftUI, thông báo, Monitor điều phối.
        .executableTarget(name: "SysMon", dependencies: ["SysMonCore"]),
        .testTarget(
            name: "SysMonCoreTests",
            dependencies: ["SysMonCore"],
            resources: [.copy("Fixtures")]
        ),
    ],
    swiftLanguageModes: [.v5]
)
