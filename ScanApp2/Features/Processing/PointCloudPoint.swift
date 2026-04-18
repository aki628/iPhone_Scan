import simd

struct PointCloudPoint {
    var position: SIMD3<Float>
    var color: SIMD3<Float> // RGB in 0...1
}
