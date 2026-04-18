import Foundation
import simd

private struct VoxelKey: Hashable {
    let x: Int32
    let y: Int32
    let z: Int32
}

final class PointCloudAccumulator {
    private let lock = NSLock()
    private(set) var voxelSize: Float
    private var voxelMap: [VoxelKey: PointCloudPoint] = [:]
    private(set) var rawIntegratedPointCount: Int = 0

    init(voxelSize: Float) {
        self.voxelSize = max(0.001, voxelSize)
    }

    var pointCount: Int {
        lock.lock()
        defer { lock.unlock() }
        return voxelMap.count
    }

    func updateVoxelSize(_ newValue: Float) {
        let clamped = max(0.001, newValue)
        lock.lock()
        let existingPoints = Array(voxelMap.values)
        voxelSize = clamped
        voxelMap.removeAll(keepingCapacity: true)
        lock.unlock()

        integrate(points: existingPoints)
    }

    func integrate(points: [PointCloudPoint]) {
        guard !points.isEmpty else { return }

        lock.lock()
        defer { lock.unlock() }

        rawIntegratedPointCount += points.count
        for point in points {
            let key = voxelKey(for: point.position, voxelSize: voxelSize)
            if voxelMap[key] == nil {
                voxelMap[key] = point
            }
        }
    }

    func points(limit: Int? = nil) -> [PointCloudPoint] {
        lock.lock()
        let snapshot = Array(voxelMap.values)
        lock.unlock()

        guard let limit, limit > 0, snapshot.count > limit else {
            return snapshot
        }

        let samplingStep = max(1, snapshot.count / limit)
        return Swift.stride(from: 0, to: snapshot.count, by: samplingStep).map { snapshot[$0] }
    }

    func reset() {
        lock.lock()
        defer { lock.unlock() }
        rawIntegratedPointCount = 0
        voxelMap.removeAll(keepingCapacity: true)
    }

    private func voxelKey(for point: SIMD3<Float>, voxelSize: Float) -> VoxelKey {
        let scaled = point / voxelSize
        return VoxelKey(
            x: Int32(floor(scaled.x)),
            y: Int32(floor(scaled.y)),
            z: Int32(floor(scaled.z))
        )
    }
}
