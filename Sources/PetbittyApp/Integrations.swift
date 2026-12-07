import AppKit
import EventKit
import ImageIO
import UniformTypeIdentifiers
import PetbittyCore

struct CompanionCalendarItem: Identifiable, Sendable {
    var id: String
    var title: String
    var start: Date
    var allDay: Bool
    var meetingURL: URL?
    static func occurrenceID(_ identifier: String?, at date: Date) -> String { "\(identifier ?? "event")|\(date.timeIntervalSince1970)" }
    static func link(in text: String) -> URL? {
        guard let detector = try? NSDataDetector(types:NSTextCheckingResult.CheckingType.link.rawValue) else { return nil }
        return detector.matches(in:text,range:NSRange(text.startIndex...,in:text)).compactMap(\.url).first { $0.scheme == "https" }
    }
}

struct DownloadTracker {
    private var partials: Set<String> = []
    private var started = false
    private var eligible: Set<String> = []
    private(set) var activeCount = 0
    static func base(_ name: String) -> String? {
        for suffix in [".crdownload",".download",".part"] where name.lowercased().hasSuffix(suffix) { return String(name.dropLast(suffix.count)) }
        return nil
    }
    mutating func observe(_ names: [String]) -> [String] {
        let current = Set(names.compactMap(Self.base))
        for base in current.subtracting(partials) where !names.contains(base) { eligible.insert(base) }
        let complete = started ? partials.subtracting(current).filter { eligible.contains($0) && names.contains($0) }.sorted() : []
        eligible.formIntersection(current)
        partials = current; activeCount = current.count; started = true
        return complete
    }
}

@MainActor final class CompanionIntegrations {
    private let calendars = EKEventStore()
    private var downloadTracker = DownloadTracker()
    private var musicBusy = false
    private var downloadBookmark: Data?
    func connectCalendar() async throws -> Bool { try await calendars.requestFullAccessToEvents() }
    var calendarAuthorized: Bool { EKEventStore.authorizationStatus(for:.event) == .fullAccess }
    func upcoming(at now: Date) async -> [CompanionCalendarItem] {
        guard calendarAuthorized else { return [] }
        return await Task.detached(priority:.utility) {
        let calendars = EKEventStore()
        let predicate = calendars.predicateForEvents(withStart:now.addingTimeInterval(-60),end:now.addingTimeInterval(86400),calendars:nil)
        return Array(calendars.events(matching:predicate).sorted { $0.startDate < $1.startDate }.prefix(30)).map { event in
            CompanionCalendarItem(id:CompanionCalendarItem.occurrenceID(event.eventIdentifier,at:event.startDate),title:String((event.title ?? "Event").prefix(200)),start:event.startDate,allDay:event.isAllDay,
                                  meetingURL:event.url?.scheme == "https" ? event.url : CompanionCalendarItem.link(in:event.notes ?? ""))
        }
        }.value
    }
    private let artworkLoader = MediaArtworkLoader()
    // Retained for callers that display the compact automatic Balloon message.
    func readMusic(includeMusic: Bool = true, includeSpotify: Bool = false) async throws -> String? {
        try await readPlayingMedia(includeMusic:includeMusic,includeSpotify:includeSpotify)?.balloonText
    }
    func readPlayingMedia(includeMusic: Bool = true, includeSpotify: Bool = false) async throws -> PlayingMedia? {
        guard var media = try await readMediaMetadata(includeMusic:includeMusic,includeSpotify:includeSpotify) else { return nil }
        try Task.checkCancellation()
        if let url = media.artworkURL {
            do { media.artworkData = try await artworkLoader.load(url) }
            catch { try Task.checkCancellation() } // A cover failure never hides the actual track.
        }
        try Task.checkCancellation()
        return media
    }
    private func readMediaMetadata(includeMusic: Bool, includeSpotify: Bool) async throws -> PlayingMedia? {
        while musicBusy { try await Task.sleep(nanoseconds:100_000_000) }
        try Task.checkCancellation()
        let sources = [("com.apple.Music", "Music", includeMusic), ("com.spotify.client", "Spotify", includeSpotify)]
            .filter { $0.2 && !NSRunningApplication.runningApplications(withBundleIdentifier:$0.0).isEmpty }
        guard !sources.isEmpty else { return nil }
        musicBusy = true; defer { musicBusy = false }
        let worker = Task.detached(priority:.utility) { () throws -> PlayingMedia? in
            var failure = false
            var paused: PlayingMedia?
            for (_, name, _) in sources {
                try Task.checkCancellation()
                var error: NSDictionary?
                let result = NSAppleScript(source:PlayingMedia.script(player:name))?.executeAndReturnError(&error)
                try Task.checkCancellation()
                if error != nil { failure = true; continue }
                if let result, let media = PlayingMedia.decode(result,source:name) {
                    if media.isPlaying { return media }
                    if paused == nil { paused = media }
                }
            }
            if let paused { return paused }
            if failure { throw IntegrationError.music }
            return nil
        }
        return try await withTaskCancellationHandler(operation: { try await worker.value }, onCancel: { worker.cancel() })
    }
    func controlMedia(player: String, command: MediaCommand, allowed: @MainActor () -> Bool) async throws -> Int? {
        while musicBusy { try await Task.sleep(nanoseconds:100_000_000) }
        try Task.checkCancellation()
        guard allowed(), let bundle = MediaCommand.bundle(for:player),
              !NSRunningApplication.runningApplications(withBundleIdentifier:bundle).isEmpty else { throw IntegrationError.music }
        musicBusy = true; defer { musicBusy = false }
        let script = command.script(player:player)
        return try await Task.detached(priority:.utility) {
            var error: NSDictionary?
            let result = NSAppleScript(source:script)?.executeAndReturnError(&error)
            guard error == nil else { throw IntegrationError.music }
            if case .volume = command { return result.map { Int($0.int32Value) } }
            if case .setVolume = command { return result.map { Int($0.int32Value) } }
            return nil
        }.value
    }

    func inspectDownloads(bookmark: Data) async -> (active: Int,completed: [String]) {
        if downloadBookmark != bookmark { downloadTracker = DownloadTracker(); downloadBookmark = bookmark }
        let names: [String]? = await Task.detached(priority:.utility) {
            var stale = false
            guard let url = try? URL(resolvingBookmarkData:bookmark,options:[.withSecurityScope,.withoutUI,.withoutMounting],relativeTo:nil,bookmarkDataIsStale:&stale) else { return nil }
            let access = url.startAccessingSecurityScopedResource(); defer { if access { url.stopAccessingSecurityScopedResource() } }
            guard let enumerator = FileManager.default.enumerator(at:url,includingPropertiesForKeys:nil,options:[.skipsSubdirectoryDescendants,.skipsHiddenFiles]) else { return nil }
            var result: [String] = []
            while let file = enumerator.nextObject() as? URL {
                result.append(file.lastPathComponent)
                if result.count >= 10000 { break }
            }
            return result
        }.value
        guard downloadBookmark == bookmark, let names else { return (0,[]) }
        let completed = downloadTracker.observe(names)
        return (downloadTracker.activeCount,completed)
    }
    enum IntegrationError: LocalizedError {
        case music
        var errorDescription: String? { "A selected media player could not be read. Check Automation access in macOS Settings. Only running Music and Spotify players are supported." }
    }
}

struct PlayingMedia: Equatable, Sendable {
    let source: String
    let title: String
    let artist: String
    let trackID: String
    let isPlaying: Bool
    var artworkData: Data?
    let artworkURL: URL?
    init?(source: String, title: String, artist: String, trackID: String = "", isPlaying: Bool = true, artworkData: Data? = nil, artworkURL: URL? = nil) {
        let cleaned = title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !cleaned.isEmpty, MediaCommand.bundle(for:source) != nil else { return nil }
        self.source = source; self.title = String(cleaned.prefix(200))
        self.artist = String(artist.trimmingCharacters(in:.whitespacesAndNewlines).prefix(200))
        self.trackID = String(trackID.prefix(500)); self.isPlaying = isPlaying
        self.artworkData = artworkData.flatMap(MediaArtwork.validatedImage)
        self.artworkURL = artworkURL.flatMap { MediaArtwork.url($0.absoluteString) }
    }
    var balloonText: String { source + " · " + title + (artist.isEmpty ? "" : " — " + artist) }
    static func decode(_ result: NSAppleEventDescriptor, source: String) -> PlayingMedia? {
        guard result.numberOfItems >= 5 else { return nil }
        let artwork = result.atIndex(4)
        return PlayingMedia(source:source,title:result.atIndex(1)?.stringValue ?? "",artist:result.atIndex(2)?.stringValue ?? "",
                            trackID:result.atIndex(3)?.stringValue ?? "",isPlaying:result.atIndex(5)?.booleanValue ?? false,
                            artworkData:source == "Music" ? artwork?.data : nil,
                            artworkURL:source == "Spotify" ? artwork?.stringValue.flatMap(MediaArtwork.url) : nil)
    }
    static func script(player: String) -> String {
        guard MediaCommand.bundle(for:player) != nil else { return "return {}" }
        let artwork = player == "Music" ? "raw data of artwork 1 of mediaTrack" : "artwork url of mediaTrack"
        let identifier = player == "Music" ? "persistent ID of mediaTrack" : "id of mediaTrack"
        return """
        if application "\(player)" is running then
            tell application "\(player)"
                if player state is playing or player state is paused then
                    set mediaTrack to current track
                    set trackTitle to name of mediaTrack
                    set trackArtist to artist of mediaTrack
                    set trackIdentifier to ""
                    set trackArtwork to missing value
                    try
                        set trackIdentifier to \(identifier)
                    end try
                    try
                        set trackArtwork to \(artwork)
                    end try
                    return {trackTitle, trackArtist, trackIdentifier, trackArtwork, player state is playing}
                end if
            end tell
        end if
        return {}
        """
    }
}

// Both providers cross the same strict byte/pixel boundary before an image reaches SwiftUI.
enum MediaArtwork {
    static let maximumBytes = 4 * 1024 * 1024
    static func url(_ text: String) -> URL? {
        guard text.utf8.count <= 4096, let url = URL(string:text), url.scheme?.lowercased() == "https",
              let host = url.host?.lowercased(), host.contains("."), !host.hasSuffix(".local"), !host.hasSuffix(".localhost"),
              !host.allSatisfy({ $0.isNumber || $0 == "." }), !host.contains(":"),
              url.user == nil, url.password == nil, url.port == nil || url.port == 443 else { return nil }
        return url
    }
    static func validatedImage(_ data: Data) -> Data? {
        guard !data.isEmpty, data.count <= maximumBytes,
              let source = CGImageSourceCreateWithData(data as CFData,[kCGImageSourceShouldCache:false] as CFDictionary),
              let properties = CGImageSourceCopyPropertiesAtIndex(source,0,nil) as? [CFString:Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0, width <= 8192, height <= 8192, width * height <= 24_000_000,
              let image = CGImageSourceCreateThumbnailAtIndex(source,0,[kCGImageSourceCreateThumbnailFromImageAlways:true,
                  kCGImageSourceCreateThumbnailWithTransform:true,kCGImageSourceThumbnailMaxPixelSize:512] as CFDictionary) else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output,UTType.png.identifier as CFString,1,nil) else { return nil }
        CGImageDestinationAddImage(destination,image,nil)
        guard CGImageDestinationFinalize(destination), output.length <= maximumBytes else { return nil }
        return output as Data
    }
}

private final class ArtworkRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        // Artwork is fetched only at the exact URL supplied by the enabled player.
        completionHandler(nil)
    }
}

actor MediaArtworkLoader {
    private let configuration: URLSessionConfiguration
    init(configuration: URLSessionConfiguration = .ephemeral) { self.configuration = configuration }
    private var cache: [URL:Data] = [:]
    private var recent: [URL] = []
    func load(_ url: URL) async throws -> Data? {
        try Task.checkCancellation()
        guard MediaArtwork.url(url.absoluteString) != nil else { return nil }
        if let data = cache[url] { return data }
        let configuration = self.configuration.copy() as! URLSessionConfiguration
        configuration.httpCookieStorage = nil; configuration.urlCredentialStorage = nil; configuration.urlCache = nil
        configuration.timeoutIntervalForRequest = 8; configuration.timeoutIntervalForResource = 12
        let session = URLSession(configuration:configuration,delegate:ArtworkRedirectPolicy(),delegateQueue:nil)
        defer { session.invalidateAndCancel() }
        var request = URLRequest(url:url); request.setValue("image/*",forHTTPHeaderField:"Accept")
        let (bytes,response) = try await session.bytes(for:request)
        try Task.checkCancellation()
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
              response.expectedContentLength <= MediaArtwork.maximumBytes,
              response.mimeType?.hasPrefix("image/") == true else { return nil }
        var data = Data()
        for try await byte in bytes {
            if data.count % 16384 == 0 { try Task.checkCancellation() }
            guard data.count < MediaArtwork.maximumBytes else { return nil }
            data.append(byte)
        }
        try Task.checkCancellation()
        guard let image = MediaArtwork.validatedImage(data) else { return nil }
        cache[url] = image; recent.removeAll { $0 == url }; recent.append(url)
        while recent.count > 8 || cache.values.reduce(0,{ $0 + $1.count }) > 8 * 1024 * 1024 {
            cache.removeValue(forKey:recent.removeFirst())
        }
        return image
    }
}

enum MediaCommand: Sendable {
    case volume, setVolume(Int), playPause, next, previous
    static func bundle(for player: String) -> String? { player == "Music" ? "com.apple.Music" : player == "Spotify" ? "com.spotify.client" : nil }
    func script(player: String) -> String {
        guard Self.bundle(for:player) != nil else { return "return" }
        let property = "sound volume"
        let action: String
        switch self {
        case .volume: action = "return \(property)"
        case .setVolume(let level): action = "set \(property) to \(min(100,max(0,level)))\nreturn \(property)"
        case .playPause: action = "playpause"
        case .next: action = "next track"
        case .previous: action = "previous track"
        }
        return "if application \"\(player)\" is running then\ntell application \"\(player)\"\n\(action)\nend tell\nelse\nerror \"Player is not running\"\nend if"
    }
}
