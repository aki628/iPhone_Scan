import Foundation
import simd

enum PointCloudPLYWriter {
    static func makeDefaultOutputURL() -> URL {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        let timestamp = formatter.string(from: Date()).replacingOccurrences(of: ":", with: "-")
        let fileName = "pointcloud-\(timestamp).ply"
        return FileManager.default.temporaryDirectory.appendingPathComponent(fileName)
    }

    static func writeASCII(points: [SIMD3<Float>], to url: URL) throws {
        var lines: [String] = []
        lines.reserveCapacity(points.count + 16)
        lines.append("ply")
        lines.append("format ascii 1.0")
        lines.append("element vertex \(points.count)")
        lines.append("property float x")
        lines.append("property float y")
        lines.append("property float z")
        lines.append("end_header")

        for point in points {
            lines.append("\(point.x) \(point.y) \(point.z)")
        }

        let text = lines.joined(separator: "\n")
        try text.write(to: url, atomically: true, encoding: .utf8)
    }
}
