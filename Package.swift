// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "TrueDrive",
    platforms: [.macOS(.v13)],
    products: [
        .executable(name: "TrueDrive", targets: ["TrueDrive"]),
        .executable(name: "truedrive-cli", targets: ["TrueDriveCLI"]),
        .library(name: "DriveCore", targets: ["DriveCore"]),
    ],
    targets: [
        .target(
            name: "CDriveKit",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .target(
            name: "DriveCore",
            dependencies: ["CDriveKit"],
            linkerSettings: [.linkedFramework("DiskArbitration"), .linkedFramework("IOKit")]
        ),
        .executableTarget(name: "TrueDrive", dependencies: ["DriveCore"]),
        .executableTarget(name: "TrueDriveCLI", dependencies: ["DriveCore"]),
        .testTarget(name: "DriveCoreTests", dependencies: ["DriveCore"]),
    ]
)
