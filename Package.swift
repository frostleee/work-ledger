// swift-tools-version: 5.9
import PackageDescription

let package = Package(
    name: "WorkLedger",
    platforms: [.macOS(.v14)],
    products: [.executable(name: "WorkLedger", targets: ["WorkLedger"])],
    targets: [
        .target(name: "WorkLedgerCore"),
        .executableTarget(name: "WorkLedger", dependencies: ["WorkLedgerCore"]),
        .testTarget(name: "WorkLedgerCoreTests", dependencies: ["WorkLedgerCore"]),
    ]
)
