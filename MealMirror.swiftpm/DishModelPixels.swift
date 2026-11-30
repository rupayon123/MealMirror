import CoreGraphics
import CoreML
import Foundation
import ImageIO

/// Exact pixel preparation shared with the MobileNetV3 training transform.
enum DishModelPixels {
    enum Failure: Error { case unsupportedImageSize, cannotDrawImage }
    static let modelInputSide = 224
    static let maximumDecodedPixels = 16_000_000

    /// For the camera path, pass only a CGImage whose orientation was already normalized.
    /// The scope here is opaque SDR imagery. Alpha blending and profile conversions can differ from Pillow.
    static func prepareUpright(_ image: CGImage) throws -> MLMultiArray {
        let width = image.width, height = image.height
        try validate(width, height)
        var rgba = [UInt8](repeating: 0, count: width * height * 4)
        let rendered = rgba.withUnsafeMutableBytes { bytes -> Bool in
            guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let ctx = CGContext(data: bytes.baseAddress, width: width, height: height,
                                      bitsPerComponent: 8, bytesPerRow: width * 4, space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
                                                | CGBitmapInfo.byteOrder32Big.rawValue) else { return false }
            ctx.setBlendMode(.copy)
            ctx.interpolationQuality = .none
            ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard rendered else { throw Failure.cannotDrawImage }

        let shortSide = min(width, height)
        let targetW = width * 256 / shortSide, targetH = height * 256 / shortSide
        let side = modelInputSide
        let xOffset = Int((Double(targetW - side) / 2).rounded(.toNearestOrEven))
        let yOffset = Int((Double(targetH - side) / 2).rounded(.toNearestOrEven))
        let hx = (0..<side).map { coefficients(from: width, to: targetW, index: $0 + xOffset) }
        let hy = (0..<side).map { coefficients(from: height, to: targetH, index: $0 + yOffset) }
        // Resize only the output columns that survive the crop. Rounding/clipping between
        // separable passes matches the PIL 8-bit RGB path used by the reference transform.
        var partial = [UInt8](repeating: 0, count: height * side * 3)
        for y in 0..<height {
            for x in 0..<side {
                let (start, weights) = hx[x]
                let src = (y * width + start) * 4
                let dst = (y * side + x) * 3
                for c in 0..<3 {
                    var value = 1 << 21
                    for k in weights.indices { value += Int(rgba[src + k * 4 + c]) * weights[k] }
                    partial[dst + c] = UInt8(clamping: value >> 22)
                }
            }
        }
        let tensor = try MLMultiArray(shape: [1, 3, NSNumber(value: side), NSNumber(value: side)], dataType: .float32)
        let strides = tensor.strides.map(\.intValue)
        let values = tensor.dataPointer.bindMemory(to: Float.self, capacity: tensor.count)
        let means: [Float] = [0.485, 0.456, 0.406], stds: [Float] = [0.229, 0.224, 0.225]
        for y in 0..<side {
            let (start, weights) = hy[y]
            for x in 0..<side {
                let src = (start * side + x) * 3
                for c in 0..<3 {
                    var value = 1 << 21
                    for k in weights.indices { value += Int(partial[src + k * side * 3 + c]) * weights[k] }
                    let q = Float(UInt8(clamping: value >> 22)) / 255
                    values[c * strides[1] + y * strides[2] + x * strides[3]] = (q - means[c]) / stds[c]
                }
            }
        }
        return tensor
    }

    private static func validate(_ w: Int, _ h: Int) throws {
        guard w > 0, h > 0, w <= 8192, h <= 8192, w * h <= maximumDecodedPixels,
              max(w, h) <= 8 * min(w, h) else { throw Failure.unsupportedImageSize }
    }

    private static func cubic(_ d: Double) -> Double {
        let x = abs(d)
        if x < 1 { return ((1.5 * x - 2.5) * x) * x + 1 }
        if x < 2 { return (((x - 5) * x + 8) * x - 4) * -0.5 }
        return 0
    }

    private static func coefficients(from input: Int, to output: Int, index: Int) -> (Int, [Int]) {
        let scale = Double(input) / Double(output)
        let filterScale = max(1, scale)
        let center = (Double(index) + 0.5) * scale
        let left = max(0, Int(center - 2 * filterScale + 0.5))
        let right = min(input, Int(center + 2 * filterScale + 0.5))
        let weights = (left..<right).map { cubic((Double($0) + 0.5 - center) / filterScale) }
        let sum = weights.reduce(0, +)
        return (left, weights.map { Int(($0 / sum * Double(1 << 22)).rounded()) })
    }
}
