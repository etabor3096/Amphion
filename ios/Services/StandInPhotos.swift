#if DEBUG
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// For UI tests: `-uitest-artwork-photo <kind>` makes Choose from Photos hand over a made-up photo instead of opening the
/// system picker, which runs outside the app where a test can't reliably drive it. `png` is a 1600 × 1200 PNG, `gif` a
/// GIF (a type RC-17 doesn't accept) and `large` a file over the size limit. The checks, crop and upload are real.
enum StandInPhotos {
    static var requested: Data? {
        let arguments = ProcessInfo.processInfo.arguments
        guard let index = arguments.firstIndex(of: "-uitest-artwork-photo"), index + 1 < arguments.count else {
            return nil
        }
        switch arguments[index + 1] {
        case "gif": return image(width: 64, height: 64, type: .gif)
        case "large": return Data(count: ArtworkImage.maxSourceBytes + 1)
        default: return image(width: 1600, height: 1200, type: .png)
        }
    }

    /// Stripes of color, so a crop shows which part was kept.
    static func image(width: Int, height: Int, type: UTType) -> Data? {
        guard
            let context = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }
        let colors: [(CGFloat, CGFloat, CGFloat)] = [(0.18, 0.49, 0.36), (0.95, 0.65, 0.35), (0.1, 0.09, 0.08)]
        let stripe = CGFloat(width) / CGFloat(colors.count)
        for (index, color) in colors.enumerated() {
            context.setFillColor(red: color.0, green: color.1, blue: color.2, alpha: 1)
            context.fill(CGRect(x: CGFloat(index) * stripe, y: 0, width: stripe, height: CGFloat(height)))
        }
        guard let image = context.makeImage() else { return nil }
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, type.identifier as CFString, 1, nil) else {
            return nil
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}
#endif
