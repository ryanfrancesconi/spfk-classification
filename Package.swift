// swift-tools-version: 6.2
// Copyright Ryan Francesconi. All Rights Reserved. Revision History at https://github.com/ryanfrancesconi

import PackageDescription

let package = Package(
    name: "spfk-classification",
    defaultLocalization: "en",
    platforms: [.macOS(.v15), .iOS(.v18),],
    products: [
        .library(
            name: "SPFKClassification",
            targets: ["SPFKClassification",]
        ),
    ],
    dependencies: [
        .package(url: "https://github.com/ryanfrancesconi/spfk-base", from: "1.2.3"),
        .package(url: "https://github.com/ryanfrancesconi/spfk-video", from: "2.0.0"),
        .package(url: "https://github.com/ryanfrancesconi/spfk-matroska", from: "2.0.0"),
        .package(url: "https://github.com/ryanfrancesconi/spfk-audio-base", from: "1.6.1"),
        .package(url: "https://github.com/ryanfrancesconi/spfk-search", from: "1.5.1"),
        .package(url: "https://github.com/ryanfrancesconi/spfk-testing", from: "1.1.1"),
    ],
    targets: [
        .target(
            name: "SPFKClassification",
            dependencies: [
                .product(name: "SPFKAudioBase", package: "spfk-audio-base"),
                .product(name: "SPFKBase", package: "spfk-base"),
                .product(name: "SPFKVideo", package: "spfk-video"),
                .product(name: "SPFKMatroska", package: "spfk-matroska"),
                .product(name: "SPFKSearch", package: "spfk-search"),
            ]
        ),
        .testTarget(
            name: "SPFKClassificationTests",
            dependencies: [
                .targetItem(name: "SPFKClassification", condition: nil),
                .product(name: "SPFKAudioBase", package: "spfk-audio-base"),
                .product(name: "SPFKSearch", package: "spfk-search"),
                .product(name: "SPFKTesting", package: "spfk-testing"),
                .product(name: "SPFKBaseTesting", package: "spfk-base"),
            ],
            resources: [
                .copy("Resources/SigLIP2TextFixtures.json"),
                .copy("Resources/CLAPTextFixtures.json"),
                .copy("Resources/CLAPAudioFixtureVectors.f32"),
                .copy("Resources/ContentKeywordFixtures.json"),
            ]
        ),
    ]
)
