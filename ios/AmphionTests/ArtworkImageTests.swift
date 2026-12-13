import CoreGraphics
import ImageIO
import UniformTypeIdentifiers
import XCTest

@testable import Amphion

/// RC-17: artwork accepts JPEG, PNG and HEIC, refuses other types and oversized files with a message, and is stored as a
/// square of at most 1024 × 1024 pixels and 1 MB.
final class ArtworkImageTests: XCTestCase {
    func testJPEGPNGAndHEICPhotosOpen() throws {
        for type in [UTType.jpeg, .png] {
            let data = try XCTUnwrap(StandInPhotos.image(width: 640, height: 480, type: type))
            let image = try ArtworkImage.open(data)
            XCTAssertEqual(image.width, 640, type.identifier)
            XCTAssertEqual(image.height, 480, type.identifier)
        }
        guard let heic = StandInPhotos.image(width: 640, height: 480, type: .heic) else {
            throw XCTSkip("This simulator can't write HEIC")
        }
        XCTAssertEqual(try ArtworkImage.open(heic).width, 640)
    }

    func testOtherTypesAreRefusedNamingTheAcceptedOnes() throws {
        let gif = try XCTUnwrap(StandInPhotos.image(width: 32, height: 32, type: .gif))
        XCTAssertThrowsError(try ArtworkImage.open(gif)) { error in
            XCTAssertEqual(error as? ArtworkRejection, .unsupported)
        }
        XCTAssertThrowsError(try ArtworkImage.open(Data("not a photo".utf8))) { error in
            XCTAssertEqual(error as? ArtworkRejection, .unsupported)
        }
        XCTAssertEqual(
            ArtworkRejection.unsupported.message, "Amphion can't use this kind of picture. Choose a JPEG, PNG or HEIC photo.")
    }

    /// The Issue's manual check uses a 20 MB file: it is refused before it is opened.
    func testAnOversizedFileIsRefusedWithAMessage() {
        XCTAssertThrowsError(try ArtworkImage.open(Data(count: 20 * 1024 * 1024))) { error in
            XCTAssertEqual(error as? ArtworkRejection, .tooLarge)
        }
        XCTAssertThrowsError(try ArtworkImage.open(Data(count: ArtworkImage.maxSourceBytes + 1))) { error in
            XCTAssertEqual(error as? ArtworkRejection, .tooLarge)
        }
        XCTAssertEqual(
            ArtworkRejection.tooLarge.message, "This photo is over 15 MB, which is too big to use. Choose a smaller photo.")
    }

    func testABigPhotoOpensAsASmallerWorkingCopy() throws {
        let data = try XCTUnwrap(StandInPhotos.image(width: 4000, height: 3000, type: .png))
        let image = try ArtworkImage.open(data)
        XCTAssertEqual(max(image.width, image.height), ArtworkImage.workingSide)
        XCTAssertEqual(image.width * 3, image.height * 4, "the shape is kept")
    }

    /// EXIF orientation is applied, so a photo taken in portrait is not stored on its side.
    func testThePhotoIsTurnedTheRightWayUp() throws {
        let landscape = try XCTUnwrap(StandInPhotos.image(width: 300, height: 200, type: .jpeg))
        let source = try XCTUnwrap(CGImageSourceCreateWithData(landscape as CFData, nil))
        let rotated = NSMutableData()
        let destination = try XCTUnwrap(
            CGImageDestinationCreateWithData(rotated, UTType.jpeg.identifier as CFString, 1, nil))
        // 6: the camera was turned a quarter, so the picture shows 200 wide and 300 high.
        CGImageDestinationAddImageFromSource(
            destination, source, 0, [kCGImagePropertyOrientation: 6] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))

        let image = try ArtworkImage.open(rotated as Data)
        XCTAssertEqual(image.width, 200)
        XCTAssertEqual(image.height, 300)
    }

    func testTheStoredPictureIsASquareOfAtMost1024PixelsAnd1MB() throws {
        let photo = try ArtworkImage.open(try XCTUnwrap(StandInPhotos.image(width: 3000, height: 2000, type: .png)))
        let jpeg = try ArtworkImage.artwork(from: photo, crop: CGRect(x: 500, y: 0, width: 2000, height: 2000))
        XCTAssertLessThanOrEqual(jpeg.count, ArtworkImage.maxBytes)
        let stored = try ArtworkImage.open(jpeg)
        XCTAssertEqual(stored.width, 1024)
        XCTAssertEqual(stored.height, 1024)
        let source = try XCTUnwrap(CGImageSourceCreateWithData(jpeg as CFData, nil))
        XCTAssertEqual(CGImageSourceGetType(source) as String?, UTType.jpeg.identifier)
    }

    func testASmallPhotoIsNotBlownUp() throws {
        let photo = try ArtworkImage.open(try XCTUnwrap(StandInPhotos.image(width: 500, height: 400, type: .png)))
        let stored = try ArtworkImage.open(try ArtworkImage.artwork(from: photo, crop: CGRect(x: 50, y: 0, width: 400, height: 400)))
        XCTAssertEqual(stored.width, 400)
        XCTAssertEqual(stored.height, 400)
    }

    /// Noise is the hardest picture to compress: it still comes in under the limit.
    func testEvenANoisyPictureFitsTheLimit() throws {
        let side = 1024
        var bytes = [UInt8](repeating: 0, count: side * side * 4)
        var seed: UInt32 = 7
        for index in bytes.indices {
            seed = seed &* 1_664_525 &+ 1_013_904_223
            bytes[index] = UInt8(truncatingIfNeeded: seed >> 24)
        }
        let context = try XCTUnwrap(
            CGContext(
                data: &bytes, width: side, height: side, bitsPerComponent: 8, bytesPerRow: side * 4,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        let noise = try XCTUnwrap(context.makeImage())
        let small = try ArtworkImage.jpeg(noise, maxBytes: 200 * 1024)
        XCTAssertLessThanOrEqual(small.count, 200 * 1024)
        XCTAssertLessThanOrEqual(try ArtworkImage.jpeg(noise).count, ArtworkImage.maxBytes)
    }
}

/// The crop step's square, in the photo's pixels.
final class ArtworkCropTests: XCTestCase {
    func testAtFirstThePhotoFillsTheSquareCentered() {
        let crop = ArtworkCrop(imageSize: CGSize(width: 3000, height: 2000), side: 300)
        XCTAssertEqual(crop.displayedSize, CGSize(width: 450, height: 300))
        XCTAssertEqual(crop.rect, CGRect(x: 500, y: 0, width: 2000, height: 2000))
    }

    func testZoomAndMoveSelectThatPart() {
        // Twice the size, moved fully right: the left edge of the photo, the middle half of its height.
        let crop = ArtworkCrop(
            imageSize: CGSize(width: 3000, height: 2000), side: 300, zoom: 2, offset: CGSize(width: 1000, height: 0))
        let rect = crop.rect
        XCTAssertEqual(rect.minX, 0, accuracy: 0.001)
        XCTAssertEqual(rect.minY, 500, accuracy: 0.001)
        XCTAssertEqual(rect.width, 1000, accuracy: 0.001)
        XCTAssertEqual(rect.height, 1000, accuracy: 0.001)
    }

    func testThePhotoAlwaysCoversTheSquare() {
        let crop = ArtworkCrop(
            imageSize: CGSize(width: 2000, height: 2000), side: 300, zoom: 0.2, offset: CGSize(width: -80, height: 90)
        ).clamped()
        XCTAssertEqual(crop.zoom, 1)
        XCTAssertEqual(crop.offset, .zero, "a photo that only just fills the square can't move")
        let zoomedIn = ArtworkCrop(imageSize: CGSize(width: 2000, height: 2000), side: 300, zoom: 10).clamped()
        XCTAssertEqual(zoomedIn.zoom, ArtworkCrop.maxZoom)
    }
}
