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

    static func writeASCII(points: [PointCloudPoint], to url: URL) throws {
        var lines: [String] = []
        lines.reserveCapacity(points.count + 16)
        lines.append("ply")
        lines.append("format ascii 1.0")
        lines.append("element vertex \(points.count)")
        lines.append("property float x")
        lines.append("property float y")
        lines.append("property float z")
        lines.append("property uchar red")
        lines.append("property uchar green")
        lines.append("property uchar blue")
        lines.append("end_header")

        for point in points {
            let r = Int(clampToByte(point.color.x))
            let g = Int(clampToByte(point.color.y))
            let b = Int(clampToByte(point.color.z))
            lines.append("\(point.position.x) \(point.position.y) \(point.position.z) \(r) \(g) \(b)")
        }

        let text = lines.joined(separator: "\n")
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    private static func clampToByte(_ value: Float) -> UInt8 {
        let scaled = value * 255.0
        let clamped = min(max(scaled, 0.0), 255.0)
        return UInt8(clamped.rounded())
    }
}
