import SwiftUI

struct ContentView: View {
    @StateObject private var sessionManager = ARSessionManager()
    @State private var exportMessage = "未保存"

    var body: some View {
        ZStack(alignment: .topLeading) {
            PointCloudMetalView(sessionManager: sessionManager)
                .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 8) {
                Text("LiDAR Point Cloud Scanner")
                    .font(.headline)
                Text("状態: \(sessionManager.statusText)")
                Text("LiDAR対応: \(sessionManager.isLiDARSupported ? "Yes" : "No")")
                Text("最新フレーム点数: \(sessionManager.latestFramePointCount)")
                Text("統合点数: \(sessionManager.accumulatedPointCount)")
                Text("ドロップフレーム: \(sessionManager.droppedFrameCount)")
                Text("保存: \(exportMessage)")

                HStack(spacing: 12) {
                    Button("Start") {
                        sessionManager.startSession()
                    }
                    .buttonStyle(.borderedProminent)

                    Button("Stop") {
                        sessionManager.stopSession()
                    }
                    .buttonStyle(.bordered)

                    Button("Reset") {
                        sessionManager.resetAccumulation()
                    }
                    .buttonStyle(.bordered)
                }

                HStack(spacing: 12) {
                    Button("Save PLY") {
                        switch sessionManager.exportCurrentPointCloud() {
                        case .success(let url):
                            exportMessage = url.lastPathComponent
                        case .failure(let error):
                            exportMessage = error.localizedDescription
                        }
                    }
                    .buttonStyle(.bordered)

                    Toggle("Smoothed", isOn: $sessionManager.useSmoothedDepth)
                        .toggleStyle(.switch)
                }

                HStack(spacing: 8) {
                    Text("Sampling: \(sessionManager.samplingStride)")
                    Slider(
                        value: Binding(
                            get: { Double(sessionManager.samplingStride) },
                            set: { sessionManager.samplingStride = max(1, Int($0)) }
                        ),
                        in: 1...8,
                        step: 1
                    )
                }

                HStack(spacing: 8) {
                    Text(String(format: "Voxel: %.3f m", sessionManager.voxelSize))
                    Slider(
                        value: Binding(
                            get: { Double(sessionManager.voxelSize) },
                            set: { sessionManager.updateVoxelSize(Float($0)) }
                        ),
                        in: 0.005...0.08,
                        step: 0.001
                    )
                }
            }
            .padding(12)
            .background(.black.opacity(0.6))
            .foregroundColor(.white)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .padding()
        }
        .onAppear {
            sessionManager.startSession()
        }
        .onDisappear {
            sessionManager.stopSession()
        }
    }
}

#Preview {
    ContentView()
}
