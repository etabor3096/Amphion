import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Why a photo can't be a song's artwork. Each message says why and what to do instead (POLICY.md, User-facing language).
enum ArtworkRejection: Error, Equatable, Sendable {
    /// Not a JPEG, PNG or HEIC photo (RC-17).
    case unsupported
    /// Bigger than `ArtworkImage.maxSourceBytes`.
    case tooLarge
    /// The file says it is a photo but can't be opened.
    case unreadable

    var message: String {
        switch self {
        case .unsupported: String(localized: "Amphion can't use this kind of picture. Choose a JPEG, PNG or HEIC photo.")
        case .tooLarge: String(localized: "This photo is over \(ArtworkImage.maxSourceMegabytes) MB, which is too big to use. Choose a smaller photo.")
        case .unreadable: String(localized: "Amphion couldn't open this photo. Try a different one.")
        }
    }
}

/// Turns a chosen or taken photo into song artwork (RC-17): it checks the type and size, makes a working copy for the
/// crop step, then crops a square and compresses it to at most 1024 × 1024 pixels and 1 MB, as a JPEG. The security rules
/// refuse anything bigger (`firebase/storage.rules`).
enum ArtworkImage {
    /// The longest side of the stored picture.
    static let side = 1024
    /// The most the stored picture may weigh, as the security rules allow.
    static let maxBytes = 1024 * 1024
    /// The biggest photo accepted. Typical iPhone photos (HEIC, and most JPEGs) are well under it; a bigger file is refused
    /// with a message before it is decoded. The Issue sets no number, so this is a default for Elijah to confirm.
    static let maxSourceMegabytes = 15
    static let maxSourceBytes = maxSourceMegabytes * 1024 * 1024
    /// The longest side of the working copy shown in the crop step: big enough that a square zoomed in to a third of the
    /// photo is still 1024 pixels across.
    static let workingSide = 3072
    /// The photo types RC-17 accepts. An iPhone's HEIC photos may report either HEIF type.
    static let acceptedTypes: [UTType] = [.jpeg, .png, .heic, .heif]

    /// Checks a photo's size and type, then opens a working copy of it, turned the right way up.
    static func open(_ data: Data) throws(ArtworkRejection) -> CGImage {
        guard data.count <= maxSourceBytes else { throw .tooLarge }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
            let identifier = CGImageSourceGetType(source) as String?,
            let type = UTType(identifier)
        else { throw .unsupported }
        guard acceptedTypes.contains(where: { type.conforms(to: $0) }) else { throw .unsupported }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: workingSide,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw .unreadable
        }
        return image
    }

    /// The part of `image` inside `crop` (in the image's pixels), drawn on white as a square at most `side` pixels across.
    static func square(_ image: CGImage, crop: CGRect, side: Int = side) -> CGImage? {
        let crop = crop.integral.intersection(CGRect(x: 0, y: 0, width: image.width, height: image.height))
        guard !crop.isEmpty, let cropped = image.cropping(to: crop) else { return nil }
        let pixels = max(1, min(side, Int(min(crop.width, crop.height))))
        guard
            let context = CGContext(
                data: nil, width: pixels, height: pixels, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: pixels, height: pixels)
        // A see-through PNG lands on white, as a JPEG can't keep transparency.
        context.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
        context.fill(bounds)
        context.interpolationQuality = .high
        context.draw(cropped, in: bounds)
        return context.makeImage()
    }

    /// A JPEG of `image` no bigger than `maxBytes`: lower quality first, then a smaller picture if it still doesn't fit.
    static func jpeg(_ image: CGImage, maxBytes: Int = maxBytes) throws(ArtworkRejection) -> Data {
        var picture = image
        for _ in 0..<3 {
            for quality in [0.85, 0.7, 0.55, 0.4] {
                if let data = encode(picture, quality: quality), data.count <= maxBytes { return data }
            }
            let smaller = picture.width * 3 / 4
            guard smaller >= 64,
                let next = square(picture, crop: CGRect(x: 0, y: 0, width: picture.width, height: picture.height),
                    side: smaller)
            else { break }
            picture = next
        }
        throw .tooLarge
    }

    /// Crop and compress in one step: what is uploaded.
    static func artwork(from image: CGImage, crop: CGRect) throws(ArtworkRejection) -> Data {
        guard let square = square(image, crop: crop) else { throw .unreadable }
        return try jpeg(square)
    }

    private static func encode(_ image: CGImage, quality: Double) -> Data? {
        let data = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(
            destination, image, [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return data as Data
    }
}

/// The square the user moved and scaled in the crop step, in the photo's own pixels.
///
/// The photo first fills the square (its short side matches the square's side); `zoom` scales it up from there, and
/// `offset` moves it, in the square's points. The photo always covers the whole square, so nothing blank is ever stored.
struct ArtworkCrop: Equatable, Sendable {
    static let maxZoom: CGFloat = 4

    /// The photo's size in pixels.
    let imageSize: CGSize
    /// The square's side on screen, in points.
    let side: CGFloat
    var zoom: CGFloat = 1
    var offset: CGSize = .zero

    /// The photo's size on screen at this zoom.
    var displayedSize: CGSize {
        let fill = side / max(1, min(imageSize.width, imageSize.height))
        return CGSize(width: imageSize.width * fill * zoom, height: imageSize.height * fill * zoom)
    }

    /// The same crop with the zoom kept between 1 and `maxZoom` and the photo still covering the square.
    func clamped() -> ArtworkCrop {
        var crop = self
        crop.zoom = min(max(zoom, 1), Self.maxZoom)
        let shown = crop.displayedSize
        let slackX = max(0, (shown.width - side) / 2)
        let slackY = max(0, (shown.height - side) / 2)
        crop.offset = CGSize(
            width: min(max(offset.width, -slackX), slackX), height: min(max(offset.height, -slackY), slackY))
        return crop
    }

    /// The part of the photo inside the square, in the photo's pixels.
    var rect: CGRect {
        let crop = clamped()
        let shown = crop.displayedSize
        let scale = imageSize.width / max(1, shown.width)
        // The square's top-left corner, measured from the photo's top-left corner, on screen.
        let left = (shown.width - side) / 2 - crop.offset.width
        let top = (shown.height - side) / 2 - crop.offset.height
        return CGRect(x: left * scale, y: top * scale, width: side * scale, height: side * scale)
    }
}
