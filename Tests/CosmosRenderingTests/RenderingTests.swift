import CosmosRendering
import Foundation
import Testing

private let shader = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    .appending(path: "Resources/Shaders/SelfTest.metal")

@Suite struct MetalContextTests {
    @Test func drawsTheExpectedPixel() throws {
        let result = try MetalContext(shaderSource: String(contentsOf: shader, encoding: .utf8)).runSelfTest()
        #expect(!result.deviceName.isEmpty)
    }

    @Test func detectsAWrongPixel() throws {
        let source = try String(contentsOf: shader, encoding: .utf8).replacing("float4(1.0, 0.0, 0.0, 1.0)", with: "float4(0.0, 1.0, 0.0, 1.0)")
        #expect(throws: MetalContextError.wrongPixel([0, 255, 0, 255])) { try MetalContext(shaderSource: source).runSelfTest() }
    }

    @Test func reportsInvalidShaderSource() {
        #expect(throws: (any Error).self) { try MetalContext(shaderSource: "not metal") }
    }
}
