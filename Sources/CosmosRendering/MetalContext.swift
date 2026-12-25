import CoreGraphics
import Foundation
import Metal

public enum MetalContextError: Error, Equatable, Sendable {
    case noDevice
    case missingFunction(String)
    case commandFailed(String)
    case wrongPixel([UInt8])
}

/// The GPU device, queue and shader library shared by all renderers.
///
/// Shaders are compiled from source at launch because the build machine has no offline Metal compiler.
public struct MetalContext {
    public struct SelfTestResult: Equatable, Sendable {
        public let deviceName: String
        public let shaderCompileTime: Duration
    }

    public let device: any MTLDevice
    public let queue: any MTLCommandQueue
    public let library: any MTLLibrary
    public let shaderCompileTime: Duration

    public init(shaderSource: String) throws {
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else {
            throw MetalContextError.noDevice
        }
        let clock = ContinuousClock()
        let start = clock.now
        library = try device.makeLibrary(source: shaderSource, options: nil)
        shaderCompileTime = clock.now - start
        self.device = device
        self.queue = queue
    }

    /// Renders a small off-screen image and checks a pixel, proving that drawing works and not just compiling.
    public func runSelfTest() throws -> SelfTestResult {
        let size = 16
        let format = MTLPixelFormat.rgba8Unorm

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = try function("selfTestVertex")
        pipelineDescriptor.fragmentFunction = try function("selfTestFragment")
        pipelineDescriptor.colorAttachments[0].pixelFormat = format
        let pipeline = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)

        let textureDescriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: format, width: size, height: size, mipmapped: false)
        textureDescriptor.usage = .renderTarget
        textureDescriptor.storageMode = .shared

        let pass = MTLRenderPassDescriptor()
        guard let texture = device.makeTexture(descriptor: textureDescriptor) else {
            throw MetalContextError.commandFailed("texture")
        }
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store

        guard let commands = queue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else {
            throw MetalContextError.commandFailed("encoder")
        }
        encoder.setRenderPipelineState(pipeline)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        encoder.endEncoding()
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw MetalContextError.commandFailed(error.localizedDescription) }

        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&pixel, bytesPerRow: size * 4, from: MTLRegionMake2D(size / 2, size / 2, 1, 1), mipmapLevel: 0)
        guard pixel == [255, 0, 0, 255] else { throw MetalContextError.wrongPixel(pixel) }
        return SelfTestResult(deviceName: device.name, shaderCompileTime: shaderCompileTime)
    }

    func function(_ name: String) throws -> any MTLFunction {
        guard let function = library.makeFunction(name: name) else { throw MetalContextError.missingFunction(name) }
        return function
    }

    /// Draws into a texture instead of a window. Returns the pixels row by row and the time the GPU took.
    func renderOffScreen(size: CGSize, scale: Double, format: MTLPixelFormat, depthFormat: MTLPixelFormat?,
                         draw: (MTLRenderPassDescriptor, any MTLCommandBuffer) -> Void) throws -> (pixels: [UInt8], gpuTime: Double) {
        let width = Int(size.width * scale), height = Int(size.height * scale)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: false)
        descriptor.usage = .renderTarget
        descriptor.storageMode = .shared
        guard let texture = device.makeTexture(descriptor: descriptor), let commands = queue.makeCommandBuffer() else {
            throw MetalContextError.commandFailed("off-screen texture")
        }
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = texture
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].storeAction = .store
        if let depthFormat {
            descriptor.pixelFormat = depthFormat
            descriptor.storageMode = .private
            pass.depthAttachment.texture = device.makeTexture(descriptor: descriptor)
        }
        draw(pass, commands)
        commands.commit()
        commands.waitUntilCompleted()
        if let error = commands.error { throw MetalContextError.commandFailed(error.localizedDescription) }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        texture.getBytes(&pixels, bytesPerRow: width * 4, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        return (pixels, commands.gpuEndTime - commands.gpuStartTime)
    }
}
