// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Hangar",
    platforms: [.macOS(.v26)],
    dependencies: [
        // Sparkle updates, the language picker and window behavior, shared by my Mac apps. Brings Sparkle.
        .package(url: "https://github.com/matguitarist/AppShellKit", from: "0.5.0"),
        // The Log page's viewer, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/LogKit", from: "0.8.0"),
        // Folder sizes, the library file and its saves, and the Keychain, shared by my apps.
        .package(url: "https://github.com/matguitarist/FileKit", from: "0.5.0"),
        // The self-test's and snapshots' plumbing, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/AppTestKit", from: "0.4.0"),
        // Steam's libraries, games, sign-in and store details, shared by my apps.
        .package(url: "https://github.com/matguitarist/SteamKit", from: "0.4.0"),
        // The processes running on this Mac, shared by my Mac apps.
        .package(url: "https://github.com/matguitarist/ProcessKit", from: "0.5.0"),
        // Controllers, their buttons' names and icons, shared by my apps.
        .package(url: "https://github.com/matguitarist/ControllerKit", from: "0.9.0"),
        // Covers stored as small HEIC and decoded off the main thread, shared by my apps.
        .package(url: "https://github.com/matguitarist/PictureKit", from: "0.5.0"),
    ],
    targets: [
        // Rules and data logic with no SwiftUI, so tests run without the app.
        .target(name: "HangarKit", dependencies: [.product(name: "LogKit", package: "LogKit"), .product(name: "FileKit", package: "FileKit"),
                                                 .product(name: "SteamKit", package: "SteamKit"), .product(name: "PictureKit", package: "PictureKit"),
                                                 .product(name: "ProcessKit", package: "ProcessKit")]),
        .executableTarget(
            name: "Hangar",
            dependencies: ["HangarKit", .product(name: "AppShellDesign", package: "AppShellKit"),
                           .product(name: "AppShellUpdates", package: "AppShellKit"),
                           .product(name: "LogKitUI", package: "LogKit"), .product(name: "FileKit", package: "FileKit"),
                           .product(name: "AppTestKit", package: "AppTestKit"), .product(name: "SteamKit", package: "SteamKit"),
                           .product(name: "ControllerKitUI", package: "ControllerKit"), .product(name: "PictureKitUI", package: "PictureKit"),
                           .product(name: "ProcessKit", package: "ProcessKit")],
            // App code runs on the main thread unless you say otherwise.
            swiftSettings: [.defaultIsolation(MainActor.self)],
            // Sparkle.framework sits in Contents/Frameworks (build.sh copies it).
            linkerSettings: [.unsafeFlags(["-Xlinker", "-rpath", "-Xlinker", "@executable_path/../Frameworks"])]
        ),
        .testTarget(name: "HangarKitTests", dependencies: ["HangarKit", .product(name: "LogKit", package: "LogKit"), .product(name: "FileKit", package: "FileKit"),
                                                          .product(name: "SteamKit", package: "SteamKit"), .product(name: "PictureKit", package: "PictureKit"),
                                                          .product(name: "ProcessKit", package: "ProcessKit")]),
    ]
)
