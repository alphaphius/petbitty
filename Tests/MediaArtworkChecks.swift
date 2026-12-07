import AppKit
import ImageIO

final class ArtworkFixtureProtocol: URLProtocol, @unchecked Sendable {
    static var png = Data()
    static var requests = 0
    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func startLoading() {
        Self.requests += 1
        let path = request.url!.path
        let content = path == "/malformed" ? Data("bad image".utf8) : path == "/stream-oversize" ? Data(repeating:0,count:4_194_305) : Self.png
        let length = path == "/oversize" ? "4194305" : String(content.count)
        let response = HTTPURLResponse(url:request.url!,statusCode:200,httpVersion:"HTTP/1.1",headerFields:path == "/stream-oversize" ? ["Content-Type":"image/png"] : ["Content-Type":"image/png","Content-Length":length])!
        client?.urlProtocol(self,didReceive:response,cacheStoragePolicy:.notAllowed)
        if path != "/slow" { client?.urlProtocol(self,didLoad:content); client?.urlProtocolDidFinishLoading(self) }
    }
    override func stopLoading() {}
}

@main struct MediaArtworkChecks {
    static func check(_ value: Bool, _ message: String) { guard value else { print("FAIL: \(message)"); exit(1) }; print("PASS: \(message)") }
    static func fixture(title: String = "Real track", artwork: NSAppleEventDescriptor) -> NSAppleEventDescriptor {
        let descriptor = NSAppleEventDescriptor.list()
        for (index, value) in [NSAppleEventDescriptor(string:title), NSAppleEventDescriptor(string:"Real artist"), NSAppleEventDescriptor(string:"track-id"), artwork, NSAppleEventDescriptor(boolean:true)].enumerated() { descriptor.insert(value,at:index + 1) }
        return descriptor
    }
    static func main() async throws {
        // Failure to retain the fourth descriptor reproduces the missing-cover bug.
        let bitmap = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:2,pixelsHigh:2,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let png = bitmap.representation(using:.png,properties:[:])!
        let bytes = NSAppleEventDescriptor(descriptorType:0x74647461,data:png)!
        let media = PlayingMedia.decode(fixture(artwork:bytes),source:"Music")
        check(media?.title == "Real track" && media?.artist == "Real artist" && media?.artworkData != nil,"Music raw artwork stays attached to typed track metadata")
        check(PlayingMedia.decode(fixture(title:" ",artwork:bytes),source:"Music") == nil,"Blank track descriptors do not invent playback")
        check(MediaArtwork.validatedImage(Data("not an image".utf8)) == nil,"Malformed artwork is rejected")
        check(MediaArtwork.validatedImage(Data(repeating:0,count:4_194_305)) == nil,"Oversized embedded artwork is rejected before decoding")
        check(MediaArtwork.validatedImage(png) != nil,"A real PNG decodes into bounded display artwork")
        let wide = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:9000,pixelsHigh:1,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        check(MediaArtwork.validatedImage(wide.representation(using:.png,properties:[:])!) == nil,"A compressed artwork with excessive dimensions is rejected before display decoding")
        let large = NSBitmapImageRep(bitmapDataPlanes:nil,pixelsWide:1024,pixelsHigh:512,bitsPerSample:8,samplesPerPixel:4,hasAlpha:true,isPlanar:false,colorSpaceName:.deviceRGB,bytesPerRow:0,bitsPerPixel:0)!
        let downsampled = MediaArtwork.validatedImage(large.representation(using:.png,properties:[:])!)!
        let displayed = NSBitmapImageRep(data:downsampled)!
        check(displayed.pixelsWide == 512 && displayed.pixelsHigh == 256,"Legitimate large artwork is downsampled for bounded native display memory")
        check(MediaArtwork.url("https://i.scdn.co/image/actual-player-cover")?.absoluteString == "https://i.scdn.co/image/actual-player-cover","Spotify keeps the exact player-provided HTTPS URL")
        for invalid in ["http://i.scdn.co/image/a", "file:///tmp/cover.png", "https://user:password@i.scdn.co/a", "https://localhost/a", "https://127.0.0.1/a", "https://i.scdn.co:8443/a"] { check(MediaArtwork.url(invalid) == nil,"Unsafe artwork URL is rejected: \(invalid)") }
        let spotify = PlayingMedia.decode(fixture(artwork:NSAppleEventDescriptor(string:"https://i.scdn.co/image/exact")),source:"Spotify")
        check(spotify?.artworkURL?.absoluteString == "https://i.scdn.co/image/exact" && spotify?.artworkData == nil,"Spotify artwork URL is preserved without treating text as image bytes")
        let loader = MediaArtworkLoader()
        let cancelled = Task { try await loader.load(URL(string:"https://i.scdn.co/image/must-never-request")!) }
        cancelled.cancel()
        do { _ = try await cancelled.value; check(false,"Cancelled artwork must throw") } catch is CancellationError { check(true,"Cancelled artwork never starts a network read") }
        // All network responses are intercepted fixtures: no Music/Spotify, private data or external request.
        ArtworkFixtureProtocol.png = png
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [ArtworkFixtureProtocol.self]
        let fixtureLoader = MediaArtworkLoader(configuration:configuration)
        let coverURL = URL(string:"https://fixture.example/cover")!
        let first = try await fixtureLoader.load(coverURL)
        let second = try await fixtureLoader.load(coverURL)
        check(first != nil && first == second && ArtworkFixtureProtocol.requests == 1,"Valid exact artwork is decoded and reused from memory without a second download")
        let malformed = try await fixtureLoader.load(URL(string:"https://fixture.example/malformed")!)
        check(malformed == nil,"Invalid network image cannot become an album cover")
        let oversize = try await fixtureLoader.load(URL(string:"https://fixture.example/oversize")!)
        check(oversize == nil,"Oversized HTTP response is rejected before body decoding")
        let oversizedStream = try await fixtureLoader.load(URL(string:"https://fixture.example/stream-oversize")!)
        check(oversizedStream == nil,"Unknown-length artwork stream stops at the byte limit")
        let requestsBeforeEviction = ArtworkFixtureProtocol.requests
        for index in 0..<9 { _ = try await fixtureLoader.load(URL(string:"https://fixture.example/cache-\(index)")!) }
        _ = try await fixtureLoader.load(coverURL)
        check(ArtworkFixtureProtocol.requests == requestsBeforeEviction + 10,"Artwork memory cache evicts older covers after eight entries")
        let slow = Task { try await fixtureLoader.load(URL(string:"https://fixture.example/slow")!) }
        try await Task.sleep(nanoseconds:50_000_000)
        slow.cancel()
        do { _ = try await slow.value; check(false,"In-flight cancellation must throw") }
        catch { check(error is CancellationError || (error as? URLError)?.code == .cancelled,"Cancellation interrupts an in-flight artwork request") }
        print("Media artwork checks passed")
    }
}
