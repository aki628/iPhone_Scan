import Foundation
import Metal
import MetalKit
import SwiftUI
import simd

private struct PointCloudUniforms {
    var viewMatrix: simd_float4x4
    var projectionMatrix: simd_float4x4
}

struct PointCloudMetalView: UIViewRepresentable {
    @ObservedObject var sessionManager: ARSessionManager

    func makeCoordinator() -> Coordinator {
        Coordinator(sessionManager: sessionManager)
    }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.renderer.device)
        context.coordinator.renderer.configure(view: view)
        sessionManager.pointCloudConsumer = context.coordinator.renderer
        return view
    }

    func updateUIView(_ uiView: MTKView, context: Context) {
        sessionManager.pointCloudConsumer = context.coordinator.renderer
    }

    final class Coordinator {
        let renderer: PointCloudRenderer

        init(sessionManager: ARSessionManager) {
            self.renderer = PointCloudRenderer()
            sessionManager.pointCloudConsumer = renderer
        }
    }
}

final class PointCloudRenderer: NSObject, MTKViewDelegate, PointCloudFrameConsumer {
    let device: MTLDevice

    private let commandQueue: MTLCommandQueue
    private let pipelineState: MTLRenderPipelineState
    private let depthStencilState: MTLDepthStencilState
    private let syncQueue = DispatchQueue(label: "scanapp.renderer.sync")

    private var pointBuffer: MTLBuffer?
    private var pointCount: Int = 0
    private var cameraTransform: simd_float4x4 = matrix_identity_float4x4

    override init() {
        guard MemoryLayout<PointCloudPoint>.stride == 32 else {
            fatalError("Unexpected PointCloudPoint layout")
        }

        guard
            let device = MTLCreateSystemDefaultDevice(),
            let commandQueue = device.makeCommandQueue(),
            let library = device.makeDefaultLibrary(),
            let vertexFunction = library.makeFunction(name: "pointCloudVertex"),
            let fragmentFunction = library.makeFunction(name: "pointCloudFragment")
        else {
            fatalError("Metal setup failed")
        }

        self.device = device
        self.commandQueue = commandQueue

        let pipelineDescriptor = MTLRenderPipelineDescriptor()
        pipelineDescriptor.vertexFunction = vertexFunction
        pipelineDescriptor.fragmentFunction = fragmentFunction
        pipelineDescriptor.colorAttachments[0].pixelFormat = .bgra8Unorm
        pipelineDescriptor.depthAttachmentPixelFormat = .depth32Float

        do {
            pipelineState = try device.makeRenderPipelineState(descriptor: pipelineDescriptor)
        } catch {
            fatalError("Failed to create pipeline state: \(error)")
        }

        let depthDescriptor = MTLDepthStencilDescriptor()
        depthDescriptor.isDepthWriteEnabled = true
        depthDescriptor.depthCompareFunction = .lessEqual
        guard let depthState = device.makeDepthStencilState(descriptor: depthDescriptor) else {
            fatalError("Failed to create depth stencil state")
        }
        depthStencilState = depthState

        super.init()
    }

    func configure(view: MTKView) {
        view.device = device
        view.delegate = self
        view.preferredFramesPerSecond = 60
        view.enableSetNeedsDisplay = false
        view.isPaused = false
        view.clearColor = MTLClearColor(red: 0.02, green: 0.02, blue: 0.02, alpha: 1.0)
        view.colorPixelFormat = .bgra8Unorm
        view.depthStencilPixelFormat = .depth32Float
    }

    func consume(pointCloud: [PointCloudPoint], cameraTransform: simd_float4x4) {
        syncQueue.async { [weak self] in
            guard let self else { return }
            self.cameraTransform = cameraTransform
            self.updatePointBuffer(with: pointCloud)
        }
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // Projection is computed every frame from current drawable size.
    }

    func draw(in view: MTKView) {
        guard
            let renderPassDescriptor = view.currentRenderPassDescriptor,
            let drawable = view.currentDrawable,
            let commandBuffer = commandQueue.makeCommandBuffer(),
            let renderEncoder = commandBuffer.makeRenderCommandEncoder(descriptor: renderPassDescriptor)
        else {
            return
        }

        var localPointBuffer: MTLBuffer?
        var localPointCount = 0
        var localCameraTransform = matrix_identity_float4x4

        syncQueue.sync {
            localPointBuffer = self.pointBuffer
            localPointCount = self.pointCount
            localCameraTransform = self.cameraTransform
        }

        guard let pointBuffer = localPointBuffer, localPointCount > 0 else {
            renderEncoder.endEncoding()
            commandBuffer.present(drawable)
            commandBuffer.commit()
            return
        }

        let aspect = Float(view.drawableSize.width / max(view.drawableSize.height, 1))
        let projection = makePerspectiveProjection(
            fovYRadians: 60.0 * (.pi / 180.0),
            aspect: aspect,
            nearZ: 0.01,
            farZ: 20.0
        )

        var uniforms = PointCloudUniforms(
            viewMatrix: localCameraTransform.inverse,
            projectionMatrix: projection
        )

        renderEncoder.setRenderPipelineState(pipelineState)
        renderEncoder.setDepthStencilState(depthStencilState)
        renderEncoder.setVertexBuffer(pointBuffer, offset: 0, index: 0)
        renderEncoder.setVertexBytes(&uniforms, length: MemoryLayout<PointCloudUniforms>.stride, index: 1)
        renderEncoder.drawPrimitives(type: .point, vertexStart: 0, vertexCount: localPointCount)

        renderEncoder.endEncoding()
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    private func updatePointBuffer(with points: [PointCloudPoint]) {
        pointCount = points.count

        guard !points.isEmpty else {
            pointBuffer = nil
            return
        }

        let requiredLength = points.count * MemoryLayout<PointCloudPoint>.stride
        if pointBuffer == nil || pointBuffer!.length < requiredLength {
            pointBuffer = device.makeBuffer(length: requiredLength, options: .storageModeShared)
        }

        guard let pointBuffer else {
            return
        }
        let base = pointBuffer.contents()

        points.withUnsafeBytes { src in
            guard let srcBase = src.baseAddress else { return }
            base.copyMemory(from: srcBase, byteCount: src.count)
        }
    }

    private func makePerspectiveProjection(
        fovYRadians: Float,
        aspect: Float,
        nearZ: Float,
        farZ: Float
    ) -> simd_float4x4 {
        let yScale = 1.0 / tan(fovYRadians * 0.5)
        let xScale = yScale / max(aspect, 0.001)
        let zRange = farZ - nearZ
        let zScale = -(farZ + nearZ) / zRange
        let wzScale = -2.0 * farZ * nearZ / zRange

        return simd_float4x4(
            SIMD4<Float>(xScale, 0, 0, 0),
            SIMD4<Float>(0, yScale, 0, 0),
            SIMD4<Float>(0, 0, zScale, -1),
            SIMD4<Float>(0, 0, wzScale, 0)
        )
    }
}
