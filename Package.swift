// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "fxmic",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [
        // The iPhone app (ios/FXMicPhone.xcodeproj) links this; the Mac executables stay macOS-only.
        .library(name: "FXMicCore", targets: ["FXMicCore"]),
    ],
    targets: [
        .target(name: "FXMicCore", path: "Sources/FXMicCore"),
        .executableTarget(name: "fxmic-cal", dependencies: ["FXMicCore"], path: "Sources/fxmic-cal"),
        .executableTarget(
            name: "FXMic",
            dependencies: ["FXMicCore"],
            path: "Sources/FXMic",
            linkerSettings: [.linkedFramework("Carbon"), .linkedFramework("AppKit"), .linkedFramework("SwiftUI"), .linkedFramework("ServiceManagement")]),
    ]
)
