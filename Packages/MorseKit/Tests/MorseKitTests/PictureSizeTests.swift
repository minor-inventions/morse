import CoreGraphics
import Foundation
import ImageIO
import MorseContext
import Testing
import UniformTypeIdentifiers

@testable import MorseCore

// The picture the brain gets is smaller than the one Morse keeps: the locator reads text
// off the full-size one on this Mac, the brain reads a copy shrunk for a faster first word
// (docs/research/assistant-latency.md).

@Suite struct PictureSizeTests {
    static func jpeg(width: Int, height: Int) throws -> Data {
        let context = try #require(
            CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width / 2, height: height))
        let image = try #require(context.makeImage())
        let data = NSMutableData()
        let destination = try #require(
            CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        #expect(CGImageDestinationFinalize(destination))
        return data as Data
    }

    static func size(_ data: Data) -> CGSize? { Screen(app: "x", picture: data).pictureSize }

    @Test("A wide picture is shrunk to the longest side asked for, keeping its shape")
    func wide() throws {
        let shrunk = try #require(PictureSize.shrunk(Self.jpeg(width: 1568, height: 980), longestSide: 768))
        #expect(Self.size(shrunk) == CGSize(width: 768, height: 480))
    }

    @Test("A tall picture is shrunk by its height")
    func tall() throws {
        let shrunk = try #require(PictureSize.shrunk(Self.jpeg(width: 900, height: 1440), longestSide: 1024))
        #expect(Self.size(shrunk) == CGSize(width: 640, height: 1024))
    }

    @Test("A picture already small enough is sent as it is")
    func small() throws {
        let original = try Self.jpeg(width: 600, height: 400)
        #expect(PictureSize.shrunk(original, longestSide: 768) == original)
    }

    @Test("What isn't a picture comes back as nothing")
    func notAPicture() {
        #expect(PictureSize.shrunk(Data("hello".utf8), longestSide: 768) == nil)
    }
}
