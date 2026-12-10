// SPDX-License-Identifier: GPL-2.0-or-later
import Metal

/// Metal could not provide something the renderer needs.
public enum MetalRendererError: Error, Equatable, CustomStringConvertible {
    /// The device, a queue, a buffer, a texture or a pipeline could not be made.
    case unavailable(String)
    /// The GPU reported an error running a command buffer.
    case commandFailed(String)

    public var description: String {
        switch self {
        case .unavailable(let what): "Metal could not provide \(what)"
        case .commandFailed(let reason): "the GPU failed a command buffer: \(reason)"
        }
    }
}

/// The pixel formats of the scene's targets. The scene is drawn in palette indices, as WinQuake draws it,
/// with the object that drew each pixel beside it.
enum TargetFormat {
    static let index = MTLPixelFormat.r8Uint
    static let veil = MTLPixelFormat.r16Uint
    static let object = MTLPixelFormat.r32Uint
    static let depth = MTLPixelFormat.depth32Float
    /// The translucent pass's scratch: the nearest translucent face's depth at each pixel.
    static let nearestTranslucent = MTLPixelFormat.r32Float
    static let presentation = MTLPixelFormat.bgra8Unorm
}

/// Every pipeline and depth state the renderer draws with, compiled once per device by the Metal 4 compiler.
struct RenderPipelines {
    let world: any MTLRenderPipelineState
    /// The translucent world pass: finding each pixel's nearest translucent face, then blending it.
    let translucentDepth: any MTLRenderPipelineState
    let translucentWorld: any MTLRenderPipelineState
    let model: any MTLRenderPipelineState
    let modelBlend: any MTLRenderPipelineState
    let sprite: any MTLRenderPipelineState
    let spriteBlend: any MTLRenderPipelineState
    let particle: any MTLRenderPipelineState
    let calibration: any MTLRenderPipelineState
    let compose: any MTLRenderPipelineState
    let present: any MTLRenderPipelineState
    let layoutProbe: any MTLComputePipelineState
    let tintProbe: any MTLComputePipelineState
    /// Nearer wins and is written: the world, models and sprites.
    let depthLess: any MTLDepthStencilState
    /// Equal depth wins too: particles, which WinQuake draws over a surface at the same depth.
    let depthLessEqual: any MTLDepthStencilState
    /// Tested, never written: translucent and special models and translucent sprites.
    let depthLessReadOnly: any MTLDepthStencilState
    /// Tested with equal depth winning, never written: the translucent world.
    let depthLessEqualReadOnly: any MTLDepthStencilState

    init(device: any MTLDevice) throws(MetalRendererError) {
        let compiler: any MTL4Compiler
        let library: any MTLLibrary
        do {
            compiler = try device.makeCompiler(descriptor: MTL4CompilerDescriptor())
            let source = MTL4LibraryDescriptor()
            source.source = ShaderSource.library
            source.name = "SwiftHeXen2"
            let options = MTLCompileOptions()
            options.preserveInvariance = true
            source.options = options
            library = try compiler.makeLibrary(descriptor: source)
        } catch {
            throw .unavailable("the shader library: \(error)")
        }
        let build = PipelineBuilder(compiler: compiler, library: library)
        world = try build.scene(vertex: "worldVertex", fragment: "worldFragment")
        translucentDepth = try build.scene(
            vertex: "worldVertex", fragment: "translucentDepthFragment", writes: [.nearestTranslucent])
        translucentWorld = try build.scene(
            vertex: "worldVertex", fragment: "worldTranslucentFragment", writes: [.index, .nearestTranslucent])
        model = try build.scene(vertex: "modelVertex", fragment: "modelFragment")
        modelBlend = try build.scene(vertex: "modelVertex", fragment: "modelBlendFragment")
        sprite = try build.scene(vertex: "spriteVertex", fragment: "spriteFragment")
        spriteBlend = try build.scene(vertex: "spriteVertex", fragment: "spriteBlendFragment")
        particle = try build.scene(vertex: "particleVertex", fragment: "particleFragment")
        calibration = try build.scene(vertex: "calibrationVertex", fragment: "calibrationFragment")
        compose = try build.render(vertex: "screenVertex", fragment: "composeFragment") {
            $0.colorAttachments[0].pixelFormat = TargetFormat.index
            $0.colorAttachments[1].pixelFormat = TargetFormat.veil
        }
        present = try build.render(vertex: "screenVertex", fragment: "presentFragment") {
            $0.colorAttachments[0].pixelFormat = TargetFormat.presentation
        }
        layoutProbe = try build.compute(function: "layoutProbe")
        tintProbe = try build.compute(function: "tintProbe")
        depthLess = try Self.depthState(device, compare: .less)
        depthLessEqual = try Self.depthState(device, compare: .lessEqual)
        depthLessReadOnly = try Self.depthState(device, compare: .less, writes: false)
        depthLessEqualReadOnly = try Self.depthState(device, compare: .lessEqual, writes: false)
    }

    private static func depthState(_ device: any MTLDevice, compare: MTLCompareFunction, writes: Bool = true)
        throws(MetalRendererError) -> any MTLDepthStencilState
    {
        let descriptor = MTLDepthStencilDescriptor()
        descriptor.depthCompareFunction = compare
        descriptor.isDepthWriteEnabled = writes
        guard let state = device.makeDepthStencilState(descriptor: descriptor) else {
            throw .unavailable("a depth state")
        }
        return state
    }
}

/// Builds pipelines from one library with the Metal 4 compiler. Depth formats are not part of a Metal 4
/// pipeline: they come from the render pass.
private struct PipelineBuilder {
    let compiler: any MTL4Compiler
    let library: any MTLLibrary

    /// The scene pass's colour attachments, in order.
    enum SceneAttachment: Int, CaseIterable {
        case index, object, nearestTranslucent
    }

    // The scene's pipelines write a palette index and an object ID unless told otherwise; only the translucent
    // pass writes its scratch depth. The pass adds the depth buffer.
    func scene(vertex: String, fragment: String, writes: Set<SceneAttachment> = [.index, .object])
        throws(MetalRendererError) -> any MTLRenderPipelineState
    {
        try render(vertex: vertex, fragment: fragment) {
            $0.colorAttachments[0].pixelFormat = TargetFormat.index
            $0.colorAttachments[1].pixelFormat = TargetFormat.object
            $0.colorAttachments[2].pixelFormat = TargetFormat.nearestTranslucent
            for attachment in SceneAttachment.allCases where !writes.contains(attachment) {
                $0.colorAttachments[attachment.rawValue].writeMask = []
            }
        }
    }

    func render(vertex: String, fragment: String, configure: (MTL4RenderPipelineDescriptor) -> Void)
        throws(MetalRendererError) -> any MTLRenderPipelineState
    {
        let descriptor = MTL4RenderPipelineDescriptor()
        descriptor.label = fragment
        descriptor.vertexFunctionDescriptor = function(vertex)
        descriptor.fragmentFunctionDescriptor = function(fragment)
        configure(descriptor)
        do {
            return try compiler.makeRenderPipelineState(descriptor: descriptor, compilerTaskOptions: nil)
        } catch {
            throw .unavailable("the \(fragment) pipeline: \(error)")
        }
    }

    func compute(function name: String) throws(MetalRendererError) -> any MTLComputePipelineState {
        let descriptor = MTL4ComputePipelineDescriptor()
        descriptor.label = name
        descriptor.computeFunctionDescriptor = function(name)
        do {
            return try compiler.makeComputePipelineState(descriptor: descriptor, compilerTaskOptions: nil)
        } catch {
            throw .unavailable("the \(name) pipeline: \(error)")
        }
    }

    private func function(_ name: String) -> MTL4LibraryFunctionDescriptor {
        let descriptor = MTL4LibraryFunctionDescriptor()
        descriptor.name = name
        descriptor.library = library
        return descriptor
    }
}
