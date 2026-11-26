// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "GM840Control",
    platforms: [.macOS(.v13)],
    targets: [
        .systemLibrary(
            name: "CUsb",
            path: "Sources/CUsb",
            pkgConfig: "libusb-1.0",
            providers: [.brew(["libusb"])]
        ),
        .target(
            name: "GM840Core",
            dependencies: ["CUsb"],
            path: "Sources/GM840Core"
        ),
        .executableTarget(
            name: "GM840Control",
            dependencies: ["GM840Core"],
            path: "Sources/GM840Control"
        ),
        .executableTarget(
            name: "gm840ctl",
            dependencies: ["GM840Core"],
            path: "Sources/gm840ctl"
        ),
        .executableTarget(
            name: "GM840CoreChecks",
            dependencies: ["GM840Core"],
            path: "Tests/GM840CoreChecks"
        ),
    ]
)
