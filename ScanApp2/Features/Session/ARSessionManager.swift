import ARKit
import Combine
import Foundation
import simd

protocol PointCloudFrameConsumer: AnyObject {
    func consume(pointCloud: [PointCloudPoint], cameraTransform: simd_float4x4)
}

enum PointCloudExportError: LocalizedError {
    case emptyPointCloud

    var errorDescription: String? {
        switch self {
        case .emptyPointCloud:
            return "点群が空のため保存できません"
        }
    }
}

final class ARSessionManager: NSObject, ObservableObject {
    @Published var statusText: String = "Idle"
    @Published var isLiDARSupported: Bool = ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth)
    @Published var latestFramePointCount: Int = 0
    @Published var accumulatedPointCount: Int = 0
    @Published var droppedFrameCount: Int = 0

    @Published var useSmoothedDepth: Bool = true
    @Published var samplingStride: Int = 4
    @Published var voxelSize: Float = 0.02

    weak var pointCloudConsumer: PointCloudFrameConsumer?

    private let session = ARSession()
    private let converter = DepthToPointCloudConverter()
    private let processingQueue = DispatchQueue(label: "scanapp.frame.processing", qos: .userInitiated)
    private let frameSemaphore = DispatchSemaphore(value: 1)

    private var accumulator = PointCloudAccumulator(voxelSize: 0.02)

    override init() {
        super.init()
        session.delegate = self
    }

    func startSession() {
        guard ARWorldTrackingConfiguration.isSupported else {
            statusText = "ARWorldTracking未対応端末"
            return
        }

        guard ARWorldTrackingConfiguration.supportsFrameSemantics(.sceneDepth) else {
            isLiDARSupported = false
            statusText = "LiDAR / SceneDepth非対応端末"
            return
        }

        isLiDARSupported = true

        let configuration = ARWorldTrackingConfiguration()
        configuration.worldAlignment = .gravity

        if useSmoothedDepth, ARWorldTrackingConfiguration.supportsFrameSemantics(.smoothedSceneDepth) {
            configuration.frameSemantics.insert(.smoothedSceneDepth)
        } else {
            configuration.frameSemantics.insert(.sceneDepth)
        }

        session.run(configuration, options: [.resetTracking, .removeExistingAnchors])
        statusText = "Running"
    }

    func stopSession() {
        session.pause()
        statusText = "Stopped"
    }

    func resetAccumulation() {
        accumulator.reset()
        latestFramePointCount = 0
        accumulatedPointCount = 0
        droppedFrameCount = 0
        pointCloudConsumer?.consume(pointCloud: [], cameraTransform: matrix_identity_float4x4)
    }

    func updateVoxelSize(_ value: Float) {
        voxelSize = value
        accumulator.updateVoxelSize(value)
        accumulatedPointCount = accumulator.pointCount
    }

    func exportCurrentPointCloud() -> Result<URL, Error> {
        let points = accumulator.points()
        guard !points.isEmpty else {
            return .failure(PointCloudExportError.emptyPointCloud)
        }

        do {
            let url = PointCloudPLYWriter.makeDefaultOutputURL()
            try PointCloudPLYWriter.writeASCII(points: points, to: url)
            return .success(url)
        } catch {
            return .failure(error)
        }
    }

    private func process(frame: ARFrame) {
        let settings = DepthToPointCloudConverter.Settings(
            samplingStride: samplingStride,
            confidenceThreshold: 1,
            minDepth: 0.05,
            maxDepth: 6.0,
            useSmoothedDepth: useSmoothedDepth
        )

        guard let framePoints = converter.makeWorldSpacePointCloud(from: frame, settings: settings) else {
            DispatchQueue.main.async { [weak self] in
                self?.statusText = "Depth unavailable"
            }
            return
        }

        accumulator.integrate(points: framePoints)
        let displayPoints = accumulator.points(limit: 180_000)
        let currentAccumulatedCount = accumulator.pointCount

        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            self.latestFramePointCount = framePoints.count
            self.accumulatedPointCount = currentAccumulatedCount
            self.pointCloudConsumer?.consume(pointCloud: displayPoints, cameraTransform: frame.camera.transform)
        }
    }
}

extension ARSessionManager: ARSessionDelegate {
    func session(_ session: ARSession, didUpdate frame: ARFrame) {
        guard frameSemaphore.wait(timeout: .now()) == .success else {
            DispatchQueue.main.async { [weak self] in
                self?.droppedFrameCount += 1
            }
            return
        }

        processingQueue.async { [weak self] in
            guard let self else { return }
            defer { self.frameSemaphore.signal() }
            self.process(frame: frame)
        }
    }

    func session(_ session: ARSession, didFailWithError error: Error) {
        DispatchQueue.main.async { [weak self] in
            self?.statusText = "ARSession error: \(error.localizedDescription)"
        }
    }

    func sessionWasInterrupted(_ session: ARSession) {
        DispatchQueue.main.async { [weak self] in
            self?.statusText = "Interrupted"
        }
    }

    func sessionInterruptionEnded(_ session: ARSession) {
        DispatchQueue.main.async { [weak self] in
            self?.statusText = "Interruption ended"
        }
        startSession()
    }
}
