import Foundation
import Synchronization
import Testing

@testable import MorseSearch

#if os(macOS)
    import CoreGraphics
    import CoreText
    import ImageIO
    import Vision

    /// Control the pixels and keep all search terms out of the filename.
    enum ImageFixture {
        case circle, square, message

        func write(_ path: String, in store: TestFolder) throws {
            let url = try store.write(path)
            let context = try #require(
                CGContext(
                    data: nil, width: 800, height: 600, bitsPerComponent: 8,
                    bytesPerRow: 0, space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: 800, height: 600))
            let shape = CGRect(x: 180, y: 80, width: 440, height: 440)
            switch self {
            case .circle:
                context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
                context.fillEllipse(in: shape)
            case .square:
                context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
                context.fill(shape)
            case .message:
                context.setFillColor(CGColor(gray: 0, alpha: 1))
                context.textPosition = CGPoint(x: 72, y: 275)
                let font = CTFontCreateWithName("Helvetica" as CFString, 60, nil)
                let line = NSAttributedString(
                    string: "Payment declined",
                    attributes: [
                        NSAttributedString.Key(kCTFontAttributeName as String): font
                    ])
                CTLineDraw(CTLineCreateWithAttributedString(line), context)
            }
            let dest = try #require(CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil))
            let image = try #require(context.makeImage())
            CGImageDestinationAddImage(dest, image, nil)
            try #require(CGImageDestinationFinalize(dest))
        }
    }
#endif

@MainActor @Suite struct ImageSearchTests {
    private let store = TestFolder()
    private var docs: URL { store.url.appending(path: "Docs").standardizedFileURL }
    private var directory: URL { store.url.appending(path: "Search") }

    @Test("Image requests use local search without stealing app, web or multi-step commands")
    func routes() {
        for task in [
            "find a photo of a dog", "show me pictures of a lake", "find the screenshot with payment declined",
            "find my images from last month", "locate my screenshot",
        ] {
            #expect(FileRequest.parse(task) != nil, "\(task)")
        }
        for task in [
            "open Photos", "open Google Photos", "open Image Capture", "open the photo editor",
            "find images of a dog online", "find a photo and send it", "find the screenshot then share it",
        ] {
            #expect(FileRequest.parse(task) == nil, "\(task)")
        }
        #expect(FileQuery("the screenshot with payment declined").terms == ["payment", "declined"])
        #expect(FileQuery("photo of a red circle").terms == ["red", "circle"])
    }

    @Test("Names, types, dates and exclusions work without a model, including unreadable pictures")
    func names() async throws {
        for path in [
            "Lake.JPG", "Lake.txt", "Screenshot Lake.png", "Screenshots/Lake.heic",
            "Hidden/Lake.webp", "Photos.photoslibrary/Lake.jpg",
        ] {
            _ = try store.write("Docs/" + path, "invalid")
        }
        let files = LocalFiles(directory: directory)
        files.add(docs)
        files.add(docs.appending(path: "Hidden"), excluding: true)
        await files.wait()
        #expect(try await files.search("lake screenshots").count == 2)
        #expect(try await files.search("lake images today").count == 3)
        #expect(try await files.search("lake photos yesterday").isEmpty)
        #expect(try await files.search("lake document").count == 1)
        let item = try #require(try await files.search("lake jpg").first)
        #expect(await files.thumbnail(item) == nil)
    }

    #if os(macOS)
        @Test("Vision can recover screenshot words with the CPU recognizer")
        func cpuRecognition() async throws {
            try ImageFixture.message.write("message.png", in: store)
            let url = store.url.appending(path: "message.png")
            let source = try #require(CGImageSourceCreateWithURL(url as CFURL, nil))
            let pixels = try #require(CGImageSourceCreateImageAtIndex(source, 0, nil))
            let words = try await FileImage(pixels: pixels).recognizeText(.fast)
            #expect(words.localizedCaseInsensitiveContains("payment declined"))
        }

        @Test("Vision reads screenshot words offline and drops them when the image changes")
        func screenshot() async throws {
            try ImageFixture.message.write("Docs/Screenshot 1.png", in: store)
            try ImageFixture.message.write("Docs/other.png", in: store)
            let files = LocalFiles(directory: directory)
            files.add(docs)
            await files.wait()
            let matches = try await files.search("payment declined")
            #expect(matches.map(\.url.lastPathComponent) == ["Screenshot 1.png"])
            let item = try #require(matches.first)
            let preview = try #require(await files.thumbnail(item))
            #expect(preview.pixels.width <= 128)
            try ImageFixture.circle.write("Docs/Screenshot 1.png", in: store)
            files.changed([docs])
            await files.wait()
            #expect(try await files.search("payment declined").isEmpty)
            files.clear()
            await files.wait()
            #expect(await files.thumbnail(item) == nil)
        }

        @Test("Only eligible images reach the encoder and unchanged pixels reuse their vectors")
        func reuse() async throws {
            try ImageFixture.circle.write("Docs/first.png", in: store)
            try ImageFixture.square.write("Docs/Private/second.png", in: store)
            _ = try store.write("Docs/unreadable.jpg", "invalid")
            let calls = Mutex(0)
            let files = LocalFiles(directory: directory)
            files.add(docs)
            files.add(docs.appending(path: "Private"), excluding: true)
            files.useEncoder(
                FileEncoder(
                    revision: "fixture",
                    documents: { rows in
                        rows.map { _ in [Float(1)] }
                    }, query: { _ in [1] },
                    image: { _ in
                        calls.withLock { $0 += 1 }
                        return [0.65]
                    }))
            await files.wait()
            #expect(try await files.search("photo of a circle").map(\.url.lastPathComponent) == ["first.png"])
            files.refresh()
            await files.wait()
            #expect(calls.withLock { $0 } == 1)
            try ImageFixture.square.write("Docs/first.png", in: store)
            files.changed([docs])
            await files.wait()
            #expect(calls.withLock { $0 } == 2)
        }
    #endif
}
