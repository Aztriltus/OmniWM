// swift-tools-version: 6.4
import Foundation
import PackageDescription

let liveChecks = ProcessInfo.processInfo.environment["OMNIWM_LIVE_CHECKS"] != nil

let package = Package(
    name: "OmniWM",
    defaultLocalization: "en",
    platforms: [
        .macOS(.v26)
    ],
    products: [
        .executable(
            name: "OmniWM",
            targets: ["OmniWMApp"]
        ),
        .executable(name: "omniwm-metadata", targets: ["OmniWMMetadataTool"]),
        .library(
            name: "OmniWMNowPlaying",
            type: .dynamic,
            targets: ["OmniWMNowPlaying"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/mattt/swift-toml.git", revision: "827506c90475e82d5a7f191f950fb3025cbdc0d6")
    ],
    targets: [
        .target(
            name: "OmniWMAutomation",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMIPC",
            dependencies: ["OmniWMAutomation"],
            path: "Sources/OmniWMIPC",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMLayerCorners",
            path: "Sources/OmniWMLayerCorners",
            cSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMAudioTap",
            path: "Sources/OmniWMAudioTap",
            cSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMNowPlaying",
            path: "Sources/OmniWMNowPlaying",
            cSettings: [
                .treatAllWarnings(as: .error)
            ],
            linkerSettings: [
                .linkedFramework("Foundation")
            ]
        ),
        .target(
            name: "OmniWMLauncherSPI",
            path: "Sources/OmniWMLauncherSPI",
            cSettings: [
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWMWiFiSPI",
            path: "Sources/OmniWMWiFiSPI",
            cSettings: [
                .treatAllWarnings(as: .error)
            ],
            linkerSettings: [
                .linkedFramework("CoreWLAN")
            ]
        ),
        .target(
            name: "OmniWMLuau",
            path: "Sources/OmniWMLuau",
            exclude: ["LICENSE.txt", "lua_LICENSE.txt", "VERSION", "Bytecode/src/BytecodeGraph.cpp"],
            cxxSettings: [
                .headerSearchPath("Common/include"),
                .headerSearchPath("Ast/include"),
                .headerSearchPath("Bytecode/include"),
                .headerSearchPath("Compiler/include"),
                .headerSearchPath("VM/include"),
                .headerSearchPath("VM/src"),
                .unsafeFlags(["-O2"], .when(configuration: .debug)),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ]
        ),
        .target(
            name: "OmniWMScriptHost",
            dependencies: ["OmniWMLuau"],
            path: "Sources/OmniWMScriptHost",
            cxxSettings: [
                .headerSearchPath("../OmniWMLuau/Ast/include"),
                .headerSearchPath("../OmniWMLuau/Common/include"),
                .unsafeFlags(["-O2"], .when(configuration: .debug)),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ] + (liveChecks ? [.define("OMNIWM_LIVE_CHECKS")] : [])
        ),
        .target(
            name: "OmniWMMetadata",
            dependencies: ["OmniWMScriptHost"]
        ),
        .executableTarget(
            name: "OmniWMMetadataTool",
            dependencies: ["OmniWMMetadata"],
            path: "Scripts/OmniWMMetadataTool"
        ),
        .target(
            name: "OmniWMMaterialColor",
            path: "Sources/OmniWMMaterialColor",
            cxxSettings: [
                .headerSearchPath("."),
                .treatAllWarnings(as: .error),
                .treatWarning("unused-command-line-argument", as: .warning)
            ]
        ),
        .target(
            name: "OmniWMShellCore",
            path: "Sources/OmniWMShellCore",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .target(
            name: "OmniWM",
            dependencies: [
                "OmniWMAutomation",
                "OmniWMIPC",
                "OmniWMAudioTap",
                "OmniWMLayerCorners",
                "OmniWMLauncherSPI",
                "OmniWMWiFiSPI",
                "OmniWMMaterialColor",
                "OmniWMMetadata",
                "OmniWMScriptHost",
                "OmniWMShellCore",
                .product(name: "TOML", package: "swift-toml")
            ],
            path: "Sources/OmniWM",
            resources: [
                .process("Resources"),
                .copy("ShellDefault"),
                .copy("ShellApps")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error),
                .interoperabilityMode(.C),
                .unsafeFlags([
                    "-Xfrontend", "-disable-round-trip-debug-types"
                ])
            ],
            linkerSettings: [
                .linkedFramework("AppKit"),
                .linkedFramework("ApplicationServices"),
                .linkedFramework("Carbon"),
                .linkedFramework("Metal"),
                .linkedFramework("MetalKit"),
                .linkedFramework("QuartzCore"),
                .linkedLibrary("z"),
                .linkedLibrary("c++"),
                .unsafeFlags(["-F/System/Library/PrivateFrameworks", "-framework", "SkyLight"])
            ]
        ),
        .executableTarget(
            name: "OmniWMApp",
            dependencies: ["OmniWM"],
            path: "Sources/OmniWMApp",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .executableTarget(
            name: "LauncherCaptureFixture",
            path: "Tests/LauncherCaptureFixture",
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ]
        ),
        .testTarget(
            name: "OmniWMTests",
            dependencies: [
                "OmniWM", "OmniWMAudioTap", "OmniWMAutomation", "OmniWMLayerCorners",
                "OmniWMMaterialColor",
                "OmniWMScriptHost",
                "OmniWMShellCore", "LauncherCaptureFixture"
            ],
            path: "Tests/OmniWMTests",
            resources: [
                .copy("Fixtures")
            ],
            swiftSettings: [
                .swiftLanguageMode(.v6),
                .treatAllWarnings(as: .error)
            ] + (liveChecks ? [.define("OMNIWM_LIVE_CHECKS")] : [])
        )
    ],
    cxxLanguageStandard: .cxx17
)
