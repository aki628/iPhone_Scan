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

    func makeWorldSpacePointCloud(from frame: ARFrame, settings: Settings) -> [PointCloudPoint]? {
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

        let capturedImage = frame.capturedImage
        guard CVPixelBufferGetPlaneCount(capturedImage) >= 2 else {
            return nil
        }

        CVPixelBufferLockBaseAddress(depthMap, .readOnly)
        CVPixelBufferLockBaseAddress(confidenceMap, .readOnly)
        CVPixelBufferLockBaseAddress(capturedImage, .readOnly)
        defer {
            CVPixelBufferUnlockBaseAddress(capturedImage, .readOnly)
            CVPixelBufferUnlockBaseAddress(confidenceMap, .readOnly)
            CVPixelBufferUnlockBaseAddress(depthMap, .readOnly)
        }

        let depthWidth = CVPixelBufferGetWidth(depthMap)
        let depthHeight = CVPixelBufferGetHeight(depthMap)
        let depthBytesPerRow = CVPixelBufferGetBytesPerRow(depthMap)

        let colorWidth = CVPixelBufferGetWidthOfPlane(capturedImage, 0)
        let colorHeight = CVPixelBufferGetHeightOfPlane(capturedImage, 0)
        let colorYBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(capturedImage, 0)
        let colorUVBytesPerRow = CVPixelBufferGetBytesPerRowOfPlane(capturedImage, 1)
        guard colorWidth > 0, colorHeight > 0 else {
            return nil
        }

        guard
            let depthBaseAddress = CVPixelBufferGetBaseAddress(depthMap),
            let confidenceBaseAddress = CVPixelBufferGetBaseAddress(confidenceMap),
            let colorYBaseAddress = CVPixelBufferGetBaseAddressOfPlane(capturedImage, 0),
            let colorUVBaseAddress = CVPixelBufferGetBaseAddressOfPlane(capturedImage, 1)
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
        var worldPoints: [PointCloudPoint] = []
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
                let worldPosition = SIMD3<Float>(pointWorld4.x, pointWorld4.y, pointWorld4.z)
                let color = sampleColor(
                    atDepthPixelX: x,
                    depthPixelY: y,
                    depthWidth: depthWidth,
                    depthHeight: depthHeight,
                    colorWidth: colorWidth,
                    colorHeight: colorHeight,
                    colorYBaseAddress: colorYBaseAddress,
                    colorUVBaseAddress: colorUVBaseAddress,
                    colorYBytesPerRow: colorYBytesPerRow,
                    colorUVBytesPerRow: colorUVBytesPerRow
                )
                worldPoints.append(PointCloudPoint(position: worldPosition, color: color))
            }
        }

        return worldPoints
    }

    private func sampleColor(
        atDepthPixelX depthX: Int,
        depthPixelY depthY: Int,
        depthWidth: Int,
        depthHeight: Int,
        colorWidth: Int,
        colorHeight: Int,
        colorYBaseAddress: UnsafeMutableRawPointer,
        colorUVBaseAddress: UnsafeMutableRawPointer,
        colorYBytesPerRow: Int,
        colorUVBytesPerRow: Int
    ) -> SIMD3<Float> {
        let u = (Float(depthX) + 0.5) / Float(max(depthWidth, 1))
        let v = (Float(depthY) + 0.5) / Float(max(depthHeight, 1))

        let colorX = min(max(Int(u * Float(colorWidth)), 0), colorWidth - 1)
        let colorY = min(max(Int(v * Float(colorHeight)), 0), colorHeight - 1)

        let yRow = colorYBaseAddress.advanced(by: colorY * colorYBytesPerRow).assumingMemoryBound(to: UInt8.self)
        let uvRow = colorUVBaseAddress
            .advanced(by: (colorY / 2) * colorUVBytesPerRow)
            .assumingMemoryBound(to: UInt8.self)

        let yValue = Float(yRow[colorX])
        let uvIndex = (colorX / 2) * 2
        let cb = Float(uvRow[uvIndex])
        let cr = Float(uvRow[uvIndex + 1])

        // BT.601 full-range YCbCr -> RGB conversion
        let r = yValue + 1.402 * (cr - 128.0)
        let g = yValue - 0.344136 * (cb - 128.0) - 0.714136 * (cr - 128.0)
        let b = yValue + 1.772 * (cb - 128.0)

        let clampedR = min(max(r, 0.0), 255.0) / 255.0
        let clampedG = min(max(g, 0.0), 255.0) / 255.0
        let clampedB = min(max(b, 0.0), 255.0) / 255.0

        return SIMD3<Float>(clampedR, clampedG, clampedB)
    }
}
