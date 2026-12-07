import Foundation
import CoreLocation
import MapKit
import PetbittyCore

struct WeatherReading: Codable, Equatable {
    var city: String
    var latitude: Double
    var longitude: Double
    var temperature: Double
    var humidity: Double?
    var wind: Double?
    var rainMM: Double?
    var symbol: String
    var forecastAt: Date
    var fetchedAt: Date
    var expiresAt: Date
    var modified: String?
    var condition: String {
        let code = symbol.replacingOccurrences(of:"_day",with:"").replacingOccurrences(of:"_night",with:"").replacingOccurrences(of:"_polartwilight",with:"")
        let names = ["clearsky":"Clear sky","fair":"Mostly clear","partlycloudy":"Partly cloudy","cloudy":"Cloudy","lightrain":"Light rain","rain":"Rain","heavyrain":"Heavy rain","rainshowers":"Rain showers","fog":"Fog","snow":"Snow","sleet":"Sleet"]
        return names[code] ?? code.replacingOccurrences(of:"_",with:" ").replacingOccurrences(of:"showers",with:" showers").capitalized
    }
    var summary: String {
        guard temperature.isFinite, (-100...70).contains(temperature) else { return "\(city) · Weather unavailable" }
        return "\(city) · \(Int(temperature.rounded()))°C · \(condition)"
    }
    var isSane: Bool {
        temperature.isFinite && (-100...70).contains(temperature) && latitude.isFinite && longitude.isFinite && (-90...90).contains(latitude) && (-180...180).contains(longitude)
        && city.count <= 100 && symbol.count <= 80
        && [forecastAt,fetchedAt,expiresAt].allSatisfy { $0.timeIntervalSinceReferenceDate.isFinite && abs($0.timeIntervalSinceReferenceDate) < 1e12 }
        && (humidity.map { $0.isFinite && (0...100).contains($0) } ?? true)
        && (wind.map { $0.isFinite && (0...150).contains($0) } ?? true)
        && (rainMM.map { $0.isFinite && (0...2000).contains($0) } ?? true)
        && (modified.map { $0.count <= 200 && !$0.unicodeScalars.contains(where:{ CharacterSet.controlCharacters.contains($0) }) } ?? true)
    }
    func isStale(at now: Date) -> Bool { now > expiresAt || now.timeIntervalSince(forecastAt) > 7200 }
    static func decode(_ data: Data, city: String, latitude: Double, longitude: Double, now: Date) throws -> WeatherReading {
        guard data.count <= 2_000_000,
              let root = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let properties = root["properties"] as? [String: Any],
              let series = properties["timeseries"] as? [[String: Any]], !series.isEmpty else { throw WeatherError.invalid }
        let formatter = ISO8601DateFormatter()
        let dated = series.compactMap { item -> (Date,[String:Any])? in
            guard let time = item["time"] as? String, let date = formatter.date(from: time) else { return nil }
            return (date,item)
        }
        guard let point = dated.min(by: { abs($0.0.timeIntervalSince(now)) < abs($1.0.timeIntervalSince(now)) }),
              abs(point.0.timeIntervalSince(now)) <= 7200,
              let body = point.1["data"] as? [String: Any], let instant = body["instant"] as? [String: Any],
              let details = instant["details"] as? [String: Any], let temperature = number(details["air_temperature"],in:-100...70) else { throw WeatherError.invalid }
        let next = body["next_1_hours"] as? [String: Any]
        let summary = (next?["summary"] as? [String:Any]) ?? ((body["next_6_hours"] as? [String:Any])?["summary"] as? [String:Any])
        let rain = number((next?["details"] as? [String:Any])?["precipitation_amount"],in:0...2000)
        return WeatherReading(city: String(city.prefix(100)), latitude: latitude, longitude: longitude, temperature: temperature,
                              humidity: number(details["relative_humidity"],in:0...100), wind: number(details["wind_speed"],in:0...150),
                              rainMM: rain, symbol: String((summary?["symbol_code"] as? String ?? "Unavailable").prefix(80)),
                              forecastAt: point.0, fetchedAt: now, expiresAt: now.addingTimeInterval(3600))
    }
    private static func number(_ raw: Any?, in range: ClosedRange<Double>) -> Double? {
        guard let value = raw as? NSNumber, CFGetTypeID(value) != CFBooleanGetTypeID() else { return nil }
        let number = value.doubleValue
        return number.isFinite && range.contains(number) ? number : nil
    }
}

enum WeatherError: LocalizedError {
    case contact, coordinates, invalid, denied, unavailable
    var errorDescription: String? {
        switch self {
        case .contact: return "MET Norway requires an identifying contact URL or email. Add yours below; no account, API key or payment is needed."
        case .coordinates: return "Enter a valid latitude and longitude, or find a city."
        case .invalid: return "The weather response was unavailable or invalid. The last cached forecast is preserved."
        case .denied: return "Location access is unavailable. Choose a city manually or enable Petbitty in macOS Location Services."
        case .unavailable: return "The weather service is temporarily unavailable. Cached data remains labelled with its update time."
        }
    }
}

@MainActor final class WeatherService: NSObject, CLLocationManagerDelegate {
    private let cache: URL
    private var manager: CLLocationManager?
    private var locationCompletion: ((Result<(String,Double,Double),Error>) -> Void)?
    init(cache: URL = AppFiles.root.appendingPathComponent("weather-cache.json")) { self.cache = cache; super.init() }
    func cached() -> WeatherReading? {
        guard let size = try? cache.resourceValues(forKeys:[.fileSizeKey]).fileSize, size < 100_000,
              let data = try? Data(contentsOf:cache) else { return nil }
        guard let reading = try? JSONDecoder().decode(WeatherReading.self,from:data), reading.isSane else { return nil }
        return reading
    }
    static func validContact(_ text: String) -> Bool {
        guard !text.isEmpty, text.count <= 240, !text.unicodeScalars.contains(where: { CharacterSet.controlCharacters.contains($0) }), !text.contains(" ") else { return false }
        if text.contains("@") && !text.contains("://") { return text.split(separator:"@").count == 2 && text.split(separator:"@").last?.contains(".") == true }
        guard let url = URL(string:text), url.scheme == "https", let host = url.host, host.contains(".") else { return false }
        return true
    }
    func fetch(_ configuration: WeatherConfiguration, now: Date = Date()) async throws -> WeatherReading {
        guard configuration.validCoordinates else { throw WeatherError.coordinates }
        guard Self.validContact(configuration.contact) else { throw WeatherError.contact }
        // Approximate city coordinates protect precision and improve server caching.
        let lat = (configuration.latitude * 100).rounded() / 100, lon = (configuration.longitude * 100).rounded() / 100
        let old = cached().flatMap { abs($0.latitude - lat) < 0.001 && abs($0.longitude - lon) < 0.001 ? $0 : nil }
        if let old, now < old.expiresAt, !old.isStale(at:now) { var reading = old; reading.city = configuration.city; return reading }
        var components = URLComponents(string:"https://api.met.no/weatherapi/locationforecast/2.0/compact")!
        components.queryItems = [URLQueryItem(name:"lat",value:String(lat)), URLQueryItem(name:"lon",value:String(lon))]
        var request = URLRequest(url:components.url!); request.timeoutInterval = 20
        request.setValue("Petbitty/0.3.0 (\(configuration.contact))",forHTTPHeaderField:"User-Agent")
        if let modified = old?.modified { request.setValue(modified,forHTTPHeaderField:"If-Modified-Since") }
        let (data,response) = try await URLSession.shared.data(for:request)
        guard let http = response as? HTTPURLResponse else { throw WeatherError.unavailable }
        var reading: WeatherReading
        if http.statusCode == 304, let old { reading = old; reading.fetchedAt = now; reading.expiresAt = now.addingTimeInterval(3600) }
        else {
            guard http.statusCode == 200 else { throw WeatherError.unavailable }
            reading = try WeatherReading.decode(data,city:configuration.city,latitude:lat,longitude:lon,now:now)
            reading.modified = http.value(forHTTPHeaderField:"Last-Modified")
        }
        let formatter = DateFormatter(); formatter.locale = Locale(identifier:"en_US_POSIX"); formatter.timeZone = TimeZone(secondsFromGMT:0); formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss zzz"
        if let expires = http.value(forHTTPHeaderField:"Expires").flatMap({ formatter.date(from:$0) }) { reading.expiresAt = min(now.addingTimeInterval(86400),max(now.addingTimeInterval(1800),expires)) }
        try FileManager.default.createDirectory(at:cache.deletingLastPathComponent(),withIntermediateDirectories:true)
        try JSONEncoder().encode(reading).write(to:cache,options:.atomic)
        return reading
    }
    func findCity(_ text: String) async throws -> (String,Double,Double) {
        if #available(macOS 26.0, *) {
            guard let request = MKGeocodingRequest(addressString:String(text.prefix(100))),
                  let place = try await request.mapItems.first else { throw WeatherError.coordinates }
            return (place.addressRepresentations?.cityName ?? text,place.location.coordinate.latitude,place.location.coordinate.longitude)
        } else {
            let placemarks = try await CLGeocoder().geocodeAddressString(String(text.prefix(100)))
            guard let place = placemarks.first, let location = place.location else { throw WeatherError.coordinates }
            return (place.locality ?? text,location.coordinate.latitude,location.coordinate.longitude)
        }
    }
    func useCurrentLocation(completion: @escaping (Result<(String,Double,Double),Error>) -> Void) {
        if manager == nil { manager = CLLocationManager(); manager?.delegate = self; manager?.desiredAccuracy = kCLLocationAccuracyKilometer }
        locationCompletion = completion
        guard let manager else { return }
        switch manager.authorizationStatus {
        case .notDetermined: manager.requestWhenInUseAuthorization()
        case .authorized, .authorizedWhenInUse: manager.requestLocation()
        default: locationCompletion?(.failure(WeatherError.denied)); locationCompletion = nil
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        Task { @MainActor [weak self] in
        guard let self else { return }
        guard locationCompletion != nil else { return }
        switch manager.authorizationStatus {
        case .authorized, .authorizedWhenInUse: manager.requestLocation()
        case .denied, .restricted: locationCompletion?(.failure(WeatherError.denied)); locationCompletion = nil
        default: break
        }
        }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in self?.locationCompletion?(.failure(error)); self?.locationCompletion = nil }
    }
    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        Task { @MainActor [weak self] in
            guard let self, let location = locations.last, let completion = locationCompletion else { return }
            locationCompletion = nil
            let city: String
            if #available(macOS 26.0, *) {
                let request = MKReverseGeocodingRequest(location:location)
                let places = try? await request?.mapItems
                city = places?.first?.addressRepresentations?.cityName ?? "Current city"
            } else {
                let places = try? await CLGeocoder().reverseGeocodeLocation(location)
                city = places?.first?.locality ?? "Current city"
            }
            completion(.success((city,location.coordinate.latitude,location.coordinate.longitude)))
        }
    }
}
