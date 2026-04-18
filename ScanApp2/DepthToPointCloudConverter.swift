import ARKit
import CoreVideo
import Foundation
import simd

final class DepthToPointCloudConverter {
    struct Settings {
        var samplingStride: Int = 4
        var confidenceThreshold: UInt8 = 1
        var minDepth: Float = 0.05
        var maxDepth: Float = 6.0
        var useSmoothedDepth: Bool = true
    }

    func makeWorldSpacePointCloud(from frame: ARFrame, settings: Settings) -> [SIMD3<Float>]? {
        let depthData: ARDepthData?
        if settings.useSmoothedDepth {
            depthData = frame.smoothedSceneDepth ?? frame.sceneDepth
        } else {
            depthData = frame.sceneDepth ?? frame.smoothedSceneDepth
        }

        guard let depthData else {
            return nil
        }

        let depthMap = depthData.depthMap
        guard let confidenceMap = depthData.confidenceMap else {
            return nil
        }

        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        CVPixelBufferLockBaseAddress(confidenceMap, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(confidenceMap, .readOnly)
            CVPixelBufferUnlockBaseAddress(depthMap, .readOnly)
        }

        let depthWidth = CVPixelBufferGetWidth(depthMap)
        let depthHeight = CVPixelBufferGetHeight(depthMap)
        let depthBytesPerRow = CVPixelBufferGetBytesPerRow(depthMap)

        guard
            let depthBaseAddress = CVPixelBufferGetBaseAddress(depthMap),
            let confidenceBaseAddress = CVPixelBufferGetBaseAddress(confidenceMap)
        else {
            return nil
        }

        let confidenceBytesPerRow = CVPixelBufferGetBytesPerRow(confidenceMap)
        let samplingStep = max(1, settings.samplingStride)

        var scaledIntrinsics = frame.camera.intrinsics
        let imageResolution = frame.camera.imageResolution
        let scaleX = Float(depthWidth) / Float(imageResolution.width)
        let scaleY = Float(depthHeight) / Float(imageResolution.height)
        scaledIntrinsics.columns.0.x *= scaleX
        scaledIntrinsics.columns.1.y *= scaleY
        scaledIntrinsics.columns.2.x *= scaleX
        scaledIntrinsics.columns.2.y *= scaleY

        let fx = scaledIntrinsics.columns.0.x
        let fy = scaledIntrinsics.columns.1.y
        let cx = scaledIntrinsics.columns.2.x
        let cy = scaledIntrinsics.columns.2.y

        let cameraToWorld = frame.camera.transform
        var worldPoints: [SIMD3<Float>] = []
        worldPoints.reserveCapacity((depthWidth / samplingStep) * (depthHeight / samplingStep))

        for y in Swift.stride(from: 0, to: depthHeight, by: samplingStep) {
            let depthRow = depthBaseAddress.advanced(by: y * depthBytesPerRow).assumingMemoryBound(to: Float32.self)
            let confidenceRow = confidenceBaseAddress.advanced(by: y * confidenceBytesPerRow).assumingMemoryBound(to: UInt8.self)

            for x in Swift.stride(from: 0, to: depthWidth, by: samplingStep) {
                let depth = Float(depthRow[x])
                if !depth.isFinite || depth < settings.minDepth || depth > settings.maxDepth {
                    continue
                }

                let confidence = confidenceRow[x]
                if confidence < settings.confidenceThreshold {
                    continue
                }

                let pixelX = Float(x)
                let pixelY = Float(y)
                let xCamera = (pixelX - cx) * depth / fx
                let yCamera = (pixelY - cy) * depth / fy

                // Depth map is image-space (y-down, z-forward). ARKit camera is y-up, z-backward.
                let pointCamera = SIMD3<Float>(xCamera, -yCamera, -depth)
                let pointWorld4 = cameraToWorld * SIMD4<Float>(pointCamera.x, pointCamera.y, pointCamera.z, 1.0)
                worldPoints.append(SIMD3<Float>(pointWorld4.x, pointWorld4.y, pointWorld4.z))
            }
        }

        return worldPoints
    }
}
