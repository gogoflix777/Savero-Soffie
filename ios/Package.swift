// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "SaveroSoffie",
    platforms: [
        .iOS(.v17)
    ],
    products: [
        .library(
            name: "SaveroSoffie",
            targets: ["SaveroSoffie"]
        ),
        .library(
            name: "SaveroSoffieWidget",
            targets: ["SaveroSoffieWidget"]
        )
    ],
    dependencies: [
        .package(url: "https://github.com/supabase/supabase-swift.git", from: "2.55.0")
    ],
    targets: [
        .target(
            name: "SaveroSoffieShared"
        ),
        .target(
            name: "SaveroSoffie",
            dependencies: [
                "SaveroSoffieShared",
                .product(name: "Supabase", package: "supabase-swift")
            ],
            resources: [
                .process("Resources")
            ]
        ),
        .target(
            name: "SaveroSoffieWidget",
            dependencies: [
                "SaveroSoffieShared"
            ]
        )
    ]
)
