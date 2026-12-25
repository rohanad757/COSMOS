// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Cosmos",
    platforms: [.macOS(.v15)],
    targets: [
        .target(name: "CosmosCore"),
        // ERFA 2.0.1, unmodified. See Sources/CERFA/LICENSE.
        .target(name: "CERFA", exclude: ["LICENSE"]),
        .target(name: "CosmosAstronomy", dependencies: ["CosmosCore", "CERFA"]),
        .target(name: "CosmosJourney", dependencies: ["CosmosAstronomy", "CosmosCore"]),
        .target(name: "CosmosScience"),
        .target(name: "CosmosSecurity"),
        .target(name: "CosmosLocation", dependencies: ["CosmosCore"]),
        .target(name: "CosmosRendering"),
        .target(name: "CosmosPersistence", dependencies: ["CosmosCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .target(name: "CosmosUI", dependencies: [
            "CosmosAstronomy", "CosmosCore", "CosmosJourney", "CosmosLocation", "CosmosPersistence", "CosmosRendering", "CosmosScience", "CosmosSecurity",
        ]),
        .executableTarget(name: "Cosmos", dependencies: ["CosmosUI"]),
        .testTarget(name: "CosmosCoreTests", dependencies: ["CosmosCore"]),
        .target(name: "CERFASelfTest", dependencies: ["CERFA"], path: "Tests/CERFASelfTest",
                cSettings: [.define("main", to: "erfa_self_test")]),
        .testTarget(name: "CosmosAstronomyTests", dependencies: ["CosmosAstronomy", "CERFASelfTest"], exclude: ["Fixtures"]),
        .testTarget(name: "CosmosJourneyTests", dependencies: ["CosmosJourney"]),
        .testTarget(name: "CosmosScienceTests", dependencies: ["CosmosScience"]),
        .testTarget(name: "CosmosPersistenceTests", dependencies: ["CosmosPersistence"]),
        .testTarget(name: "CosmosSecurityTests", dependencies: ["CosmosSecurity"]),
        .testTarget(name: "CosmosRenderingTests", dependencies: ["CosmosRendering", "CosmosScience"]),
        .testTarget(name: "CosmosUITests", dependencies: ["CosmosUI"]),
    ],
    swiftLanguageModes: [.v6]
)
