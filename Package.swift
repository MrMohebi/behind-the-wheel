// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "BehindTheWheel",
    platforms: [.macOS(.v15)],
    targets: [
        // Pure logic with no camera or UI: alignment maths, matching, the presence timer,
        // quality rules and enrolment steps. Checked by `swift run wheel-checks`.
        .target(name: "WheelCore"),
        // The menu bar app.
        .executableTarget(name: "BehindTheWheel", dependencies: ["WheelCore"]),
        // Logic checks (XCTest and Swift Testing need full Xcode, so this is a plain program).
        .executableTarget(name: "wheel-checks", dependencies: ["WheelCore"], path: "Sources/WheelChecks"),
    ],
    swiftLanguageModes: [.v5]
)
