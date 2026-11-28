// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "oabi-remote",
    platforms: [
        .macOS(.v14),
    ],
    products: [
        .library(name: "RemoteProtocol", targets: ["RemoteProtocol"]),
        .library(name: "MacRemoteCore", targets: ["MacRemoteCore"]),
        .library(name: "WindowsCompanionContract", targets: ["WindowsCompanionContract"]),
        .executable(name: "OabiRemote", targets: ["OabiRemote"]),
        .executable(name: "RelayProbe", targets: ["RelayProbe"]),
        .executable(name: "KeyCaptureProbe", targets: ["KeyCaptureProbe"]),
    ],
    dependencies: [
        .package(url: "https://github.com/sparkle-project/Sparkle", exact: "2.7.3"),
    ],
    targets: [
        .target(
            name: "RemoteProtocol"
        ),
        .target(
            name: "WindowsCompanionContract",
            dependencies: ["RemoteProtocol"]
        ),
        // Opus 1.5.2 portable floating-point sources, with no SIMD or optional DNN.
        .target(
            name: "COpus",
            exclude: ["COPYING", "AUTHORS"],
            publicHeadersPath: "include",
            cSettings: [
                .headerSearchPath("celt"),
                .headerSearchPath("silk"),
                .headerSearchPath("silk/float"),
                .headerSearchPath("src"),
                .headerSearchPath("dnn"),
                .define("OPUS_BUILD"),
                .define("VAR_ARRAYS"),
                .define("HAVE_LRINT"),
                .define("HAVE_LRINTF"),
                .define("ENABLE_HARDENING"),
                .define("PACKAGE_VERSION", to: "\"1.5.2\""),
            ]
        ),
        .target(
            name: "MacRemoteCore",
            dependencies: ["RemoteProtocol", "WindowsCompanionContract", "COpus"]
        ),
        .executableTarget(
            name: "OabiRemote",
            dependencies: [
                "MacRemoteCore",
                .product(name: "Sparkle", package: "Sparkle"),
            ],
            // Copied into the app bundle by scripts/build_app.sh (SwiftPM resource
            // bundles are not found once the executable moves into an .app).
            exclude: ["Sounds"]
        ),
        .executableTarget(
            name: "RelayProbe",
            dependencies: ["MacRemoteCore"]
        ),
        .executableTarget(
            name: "KeyCaptureProbe",
            dependencies: ["MacRemoteCore", "RemoteProtocol"]
        ),
        .testTarget(
            name: "RemoteProtocolTests",
            dependencies: ["RemoteProtocol"]
        ),
        .testTarget(
            name: "MacRemoteCoreTests",
            dependencies: ["MacRemoteCore", "RemoteProtocol", "WindowsCompanionContract"]
        ),
    ]
)
