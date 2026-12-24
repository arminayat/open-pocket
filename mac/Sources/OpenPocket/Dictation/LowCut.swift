import Foundation

/// Takes out the rumble of a voice right at the microphone: a second-order Butterworth high-pass.
struct LowCut {
    /// The filter can lift single peaks a little.
    private static let headroom = pow(10, -4.0 / 20)

    private let b: Float, a1: Float, a2: Float
    private var x1: Float = 0, x2: Float = 0, y1: Float = 0, y2: Float = 0

    init(below frequency: Double = 140, rate: Double) {
        let w = 2 * Double.pi * frequency / rate, alpha = sin(w) / 2.0.squareRoot(), a0 = 1 + alpha
        b = Float((1 + cos(w)) / 2 / a0 * Self.headroom)
        a1 = Float(-2 * cos(w) / a0)
        a2 = Float((1 - alpha) / a0)
    }

    mutating func apply(to samples: inout [Float]) {
        for i in samples.indices {
            let x = samples[i], y = b * (x - 2 * x1 + x2) - a1 * y1 - a2 * y2
            (x2, x1, y2, y1) = (x1, x, y1, y)
            samples[i] = y
        }
    }
}
