import CoreLocation
import Foundation
import PacerCore
import SwiftUI

// MARK: - Models

enum WeatherLocationMode: String, CaseIterable, Identifiable, Codable {
    case auto
    case manual

    var id: String { rawValue }

    var label: String {
        switch self {
        case .auto: L10n.text("widgets.weather.mode.auto")
        case .manual: L10n.text("widgets.weather.mode.manual")
        }
    }
}

enum WeatherTemperatureUnit: String, CaseIterable, Identifiable, Codable {
    case celsius
    case fahrenheit

    var id: String { rawValue }

    var symbol: String { self == .celsius ? "°C" : "°F" }

    func convert(_ celsius: Double) -> Double {
        self == .celsius ? celsius : (celsius * 9.0 / 5.0) + 32.0
    }

    func formatted(_ celsius: Double, includeUnit: Bool = false) -> String {
        let value = Int(convert(celsius).rounded())
        return includeUnit ? "\(value)\(symbol)" : "\(value)°"
    }
}

struct WeatherCity: Codable, Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let region: String
    let country: String
    let latitude: Double
    let longitude: Double

    var displayLabel: String {
        let parts = [name, region, country].filter { !$0.isEmpty }
        var deduped: [String] = []
        for part in parts where !deduped.contains(part) {
            deduped.append(part)
        }
        return deduped.joined(separator: ", ")
    }
}

struct HourlyWeatherPoint: Codable, Equatable, Identifiable, Sendable {
    let timeISO: String
    let hourLabel: String
    let temperatureC: Double
    let weatherCode: Int
    let isDay: Bool

    var id: String { timeISO }
}

struct WeatherSnapshot: Codable, Equatable, Sendable {
    let cityName: String
    let latitude: Double
    let longitude: Double
    let temperatureC: Double
    let apparentTemperatureC: Double
    let highC: Double
    let lowC: Double
    let humidityPercent: Int
    let windSpeedKmh: Double
    let weatherCode: Int
    let isDay: Bool
    let hourly: [HourlyWeatherPoint]
    let updatedAt: Date
}

// MARK: - WMO Weather Code Mapping

enum WMOWeather {
    static func description(for code: Int) -> String {
        let key: String = switch code {
        case 0: "widgets.weather.wmo.clear"
        case 1: "widgets.weather.wmo.mainly_clear"
        case 2: "widgets.weather.wmo.partly_cloudy"
        case 3: "widgets.weather.wmo.overcast"
        case 45, 48: "widgets.weather.wmo.fog"
        case 51, 53, 55, 56, 57: "widgets.weather.wmo.drizzle"
        case 61, 63, 66: "widgets.weather.wmo.rain"
        case 65, 67: "widgets.weather.wmo.heavy_rain"
        case 71, 73, 75, 77, 85, 86: "widgets.weather.wmo.snow"
        case 80, 81, 82: "widgets.weather.wmo.showers"
        case 95, 96, 99: "widgets.weather.wmo.thunderstorm"
        default: "widgets.weather.wmo.unknown"
        }
        return L10n.text(key)
    }

    static func symbol(for code: Int, isDay: Bool) -> String {
        switch code {
        case 0: return isDay ? "sun.max.fill" : "moon.stars.fill"
        case 1, 2: return isDay ? "cloud.sun.fill" : "cloud.moon.fill"
        case 3: return "cloud.fill"
        case 45, 48: return "cloud.fog.fill"
        case 51, 53, 55, 56, 57: return "cloud.drizzle.fill"
        case 61, 63, 66: return "cloud.rain.fill"
        case 65, 67: return "cloud.heavyrain.fill"
        case 71, 73, 75, 77, 85, 86: return "cloud.snow.fill"
        case 80, 81, 82: return "cloud.sun.rain.fill"
        case 95, 96, 99: return "cloud.bolt.rain.fill"
        default: return "cloud.fill"
        }
    }

    static func tint(for code: Int, isDay: Bool, lightSurface: Bool) -> Color {
        switch code {
        case 0:
            return isDay
                ? (lightSurface ? Color(red: 0.85, green: 0.54, blue: 0.0) : Color(red: 1.0, green: 0.78, blue: 0.25))
                : Color(red: 0.56, green: 0.68, blue: 1.0)
        case 1, 2:
            return isDay
                ? (lightSurface ? Color(red: 0.80, green: 0.52, blue: 0.12) : Color(red: 1.0, green: 0.80, blue: 0.42))
                : Color(red: 0.62, green: 0.72, blue: 0.96)
        case 51...67, 80...82:
            return Color(red: 0.35, green: 0.72, blue: 1.0)
        case 71...77, 85...86:
            return Color(red: 0.64, green: 0.86, blue: 1.0)
        case 95...99:
            return Color(red: 0.98, green: 0.72, blue: 0.26)
        default:
            return lightSurface ? Color(white: 0.42) : Color(white: 0.76)
        }
    }
}

// MARK: - Open-Meteo API Client

enum OpenMeteoClient {
    private static let session: URLSession = {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 10
        cfg.timeoutIntervalForResource = 15
        return URLSession(configuration: cfg)
    }()

    static func searchCities(query: String, language: AppLanguage = L10n.language) async -> [WeatherCity] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return [] }
        var components = URLComponents(string: "https://geocoding-api.open-meteo.com/v1/search")
        components?.queryItems = [
            URLQueryItem(name: "name", value: trimmed),
            URLQueryItem(name: "count", value: "6"),
            URLQueryItem(name: "language", value: language == .simplifiedChinese ? "zh" : "en"),
            URLQueryItem(name: "format", value: "json")
        ]
        guard let url = components?.url else { return [] }
        guard let (data, resp) = try? await session.data(for: URLRequest(url: url)),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let results = json["results"] as? [[String: Any]] else {
            return []
        }
        return results.compactMap { item in
            guard let name = item["name"] as? String,
                  let lat = item["latitude"] as? Double,
                  let lon = item["longitude"] as? Double else { return nil }
            let idVal = (item["id"] as? Int).map(String.init) ?? "\(lat),\(lon)"
            let region = item["admin1"] as? String ?? ""
            let country = item["country"] as? String ?? ""
            return WeatherCity(id: idVal, name: name, region: region, country: country, latitude: lat, longitude: lon)
        }
    }

    static func fetchIPGeoLocation() async -> WeatherCity? {
        // Primary: geojs.io (fast, free, no key)
        if let url = URL(string: "https://get.geojs.io/v1/ip/geo.json"),
           let (data, resp) = try? await session.data(for: URLRequest(url: url)),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           let latStr = json["latitude"] as? String, let lat = Double(latStr),
           let lonStr = json["longitude"] as? String, let lon = Double(lonStr) {
            let city = (json["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let region = json["region"] as? String ?? ""
            let country = json["country"] as? String ?? ""
            let name = city.isEmpty ? (region.isEmpty ? L10n.text("widgets.weather.current_location") : region) : city
            return WeatherCity(id: "ip-geojs", name: name, region: region, country: country, latitude: lat, longitude: lon)
        }
        // Fallback: ipwho.is
        if let url = URL(string: "https://ipwho.is/"),
           let (data, resp) = try? await session.data(for: URLRequest(url: url)),
           (resp as? HTTPURLResponse)?.statusCode == 200,
           let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
           (json["success"] as? Bool) != false,
           let lat = json["latitude"] as? Double,
           let lon = json["longitude"] as? Double {
            let city = (json["city"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let region = json["region"] as? String ?? ""
            let country = json["country"] as? String ?? ""
            let name = city.isEmpty ? L10n.text("widgets.weather.current_location") : city
            return WeatherCity(id: "ip-who", name: name, region: region, country: country, latitude: lat, longitude: lon)
        }
        return nil
    }

    static func fetchForecast(latitude: Double, longitude: Double, cityName: String) async throws -> WeatherSnapshot {
        var components = URLComponents(string: "https://api.open-meteo.com/v1/forecast")
        components?.queryItems = [
            URLQueryItem(name: "latitude", value: String(format: "%.4f", latitude)),
            URLQueryItem(name: "longitude", value: String(format: "%.4f", longitude)),
            URLQueryItem(name: "current", value: "temperature_2m,relative_humidity_2m,apparent_temperature,is_day,weather_code,wind_speed_10m"),
            URLQueryItem(name: "hourly", value: "temperature_2m,weather_code,is_day"),
            URLQueryItem(name: "daily", value: "weather_code,temperature_2m_max,temperature_2m_min"),
            URLQueryItem(name: "timezone", value: "auto"),
            URLQueryItem(name: "forecast_days", value: "2")
        ]
        guard let url = components?.url else { throw URLError(.badURL) }
        let (data, resp) = try await session.data(for: URLRequest(url: url))
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try parseForecast(data: data, latitude: latitude, longitude: longitude, cityName: cityName)
    }

    static func parseForecast(data: Data, latitude: Double, longitude: Double, cityName: String, now: Date = Date()) throws -> WeatherSnapshot {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let current = json["current"] as? [String: Any],
              let temp = current["temperature_2m"] as? Double else {
            throw URLError(.cannotParseResponse)
        }
        let apparent = current["apparent_temperature"] as? Double ?? temp
        let humidity = Int((current["relative_humidity_2m"] as? Double ?? 0).rounded())
        let wind = current["wind_speed_10m"] as? Double ?? 0
        let code = current["weather_code"] as? Int ?? 0
        let isDay = (current["is_day"] as? Int ?? 1) != 0
        let currentTimeISO = current["time"] as? String ?? ""

        let daily = json["daily"] as? [String: Any]
        let high = (daily?["temperature_2m_max"] as? [Double])?.first ?? temp
        let low = (daily?["temperature_2m_min"] as? [Double])?.first ?? temp

        var upcoming: [HourlyWeatherPoint] = []
        if let hourly = json["hourly"] as? [String: Any],
           let times = hourly["time"] as? [String],
           let temps = hourly["temperature_2m"] as? [Double],
           let codes = hourly["weather_code"] as? [Int] {
            let days = hourly["is_day"] as? [Int] ?? []
            let currentHourPrefix = String(currentTimeISO.prefix(13))
            let startIdx: Int
            if !currentHourPrefix.isEmpty, let match = times.firstIndex(where: { $0.hasPrefix(currentHourPrefix) }) {
                startIdx = match + 1
            } else {
                startIdx = 0
            }
            let count = min(times.count, min(temps.count, codes.count))
            // Sample next 4 slots spaced every 2 hours for a concise horizon (e.g. +2h, +4h, +6h, +8h)
            var idx = startIdx
            while idx < count && upcoming.count < 4 {
                let iso = times[idx]
                let hourLabel = iso.count >= 16 ? String(iso.dropFirst(11).prefix(5)) : iso
                let dayFlag = idx < days.count ? (days[idx] != 0) : isDay
                upcoming.append(HourlyWeatherPoint(
                    timeISO: iso,
                    hourLabel: hourLabel,
                    temperatureC: temps[idx],
                    weatherCode: codes[idx],
                    isDay: dayFlag
                ))
                idx += 2
            }
        }

        return WeatherSnapshot(
            cityName: cityName,
            latitude: latitude,
            longitude: longitude,
            temperatureC: temp,
            apparentTemperatureC: apparent,
            highC: high,
            lowC: low,
            humidityPercent: humidity,
            windSpeedKmh: wind,
            weatherCode: code,
            isDay: isDay,
            hourly: upcoming,
            updatedAt: now
        )
    }
}

// MARK: - CoreLocation Helper

@MainActor
private final class MacLocationHelper: NSObject, CLLocationManagerDelegate {
    private let manager = CLLocationManager()
    private var continuation: CheckedContinuation<CLLocation?, Never>?

    override init() {
        super.init()
        manager.delegate = self
        manager.desiredAccuracy = kCLLocationAccuracyKilometer
    }

    func requestOneShotLocation() async -> CLLocation? {
        guard CLLocationManager.locationServicesEnabled() else { return nil }
        let status = manager.authorizationStatus
        if status == .denied || status == .restricted { return nil }

        return await withCheckedContinuation { cont in
            self.continuation = cont
            if status == .notDetermined {
                manager.requestWhenInUseAuthorization()
            }
            manager.requestLocation()
            Task { @MainActor [weak self] in
                try? await Task.sleep(nanoseconds: 4_000_000_000)
                guard let self, let pending = self.continuation else { return }
                self.continuation = nil
                pending.resume(returning: nil)
            }
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        let first = locations.first
        Task { @MainActor [weak self] in
            guard let self, let pending = self.continuation else { return }
            self.continuation = nil
            pending.resume(returning: first)
        }
    }

    nonisolated func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {
        Task { @MainActor [weak self] in
            guard let self, let pending = self.continuation else { return }
            self.continuation = nil
            pending.resume(returning: nil)
        }
    }
}

// MARK: - WeatherController

@MainActor
final class WeatherController: ObservableObject {
    static let enabledKey = "widgetWeatherEnabled"
    static let collapsedKey = "widgetWeatherCollapsed"
    static let locationModeKey = "widgetWeatherLocationMode"
    static let manualCityKey = "widgetWeatherManualCity"
    static let unitKey = "widgetWeatherUnit"
    static let cachedSnapshotKey = "widgetWeatherCachedSnapshot"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            if isEnabled { start() } else { stop() }
            onChange?()
        }
    }
    @Published var showsInCollapsedBar: Bool {
        didSet {
            defaults.set(showsInCollapsedBar, forKey: Self.collapsedKey)
            onChange?()
        }
    }
    @Published var locationMode: WeatherLocationMode {
        didSet {
            defaults.set(locationMode.rawValue, forKey: Self.locationModeKey)
            refresh(force: true)
            onChange?()
        }
    }
    @Published var manualCity: WeatherCity? {
        didSet {
            if let manualCity, let data = try? JSONEncoder().encode(manualCity) {
                defaults.set(data, forKey: Self.manualCityKey)
            } else {
                defaults.removeObject(forKey: Self.manualCityKey)
            }
            if locationMode == .manual { refresh(force: true) }
            onChange?()
        }
    }
    @Published var unit: WeatherTemperatureUnit {
        didSet {
            defaults.set(unit.rawValue, forKey: Self.unitKey)
            onChange?()
        }
    }

    @Published private(set) var snapshot: WeatherSnapshot?
    @Published private(set) var isRefreshing = false
    @Published private(set) var errorMessage: String?

    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private let demo: Bool
    private let locationHelper = MacLocationHelper()
    private var refreshTimer: Timer?
    private var fetchTask: Task<Void, Never>?

    var shouldShowInCollapsedBar: Bool {
        isEnabled && showsInCollapsedBar && snapshot != nil
    }

    init(defaults: UserDefaults = .standard, demo: Bool = false) {
        self.defaults = defaults
        self.demo = demo
        self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
        self.showsInCollapsedBar = defaults.object(forKey: Self.collapsedKey) as? Bool ?? true
        self.locationMode = defaults.string(forKey: Self.locationModeKey).flatMap(WeatherLocationMode.init(rawValue:)) ?? .auto
        self.unit = defaults.string(forKey: Self.unitKey).flatMap(WeatherTemperatureUnit.init(rawValue:)) ?? .celsius
        if let cityData = defaults.data(forKey: Self.manualCityKey),
           let decoded = try? JSONDecoder().decode(WeatherCity.self, from: cityData) {
            self.manualCity = decoded
        }
        if demo {
            installDemoWeather()
        } else if let cachedData = defaults.data(forKey: Self.cachedSnapshotKey),
                  let cached = try? JSONDecoder().decode(WeatherSnapshot.self, from: cachedData) {
            self.snapshot = cached
        }
    }

    func start() {
        guard isEnabled else { return }
        if demo {
            installDemoWeather()
            return
        }
        stop()
        refresh(force: false)
        refreshTimer = Timer.scheduledTimer(withTimeInterval: 30 * 60, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        }
    }

    func stop() {
        refreshTimer?.invalidate(); refreshTimer = nil
        fetchTask?.cancel(); fetchTask = nil
    }

    func selectManualCity(_ city: WeatherCity) {
        manualCity = city
        if locationMode != .manual {
            locationMode = .manual
        } else {
            refresh(force: true)
        }
    }

    func refresh(force: Bool = true) {
        guard isEnabled, !demo else { return }
        if !force, let snapshot, Date().timeIntervalSince(snapshot.updatedAt) < 15 * 60 {
            return
        }
        fetchTask?.cancel()
        isRefreshing = true
        errorMessage = nil
        let mode = locationMode
        let chosenManual = manualCity

        fetchTask = Task { [weak self] in
            guard let self else { return }
            defer {
                if !Task.isCancelled { self.isRefreshing = false }
            }
            let target: WeatherCity?
            switch mode {
            case .manual:
                target = chosenManual
            case .auto:
                target = await self.resolveAutoLocation()
            }
            guard !Task.isCancelled else { return }
            guard let target else {
                self.errorMessage = mode == .manual
                    ? L10n.text("widgets.weather.error.no_city")
                    : L10n.text("widgets.weather.error.location")
                return
            }
            do {
                let result = try await OpenMeteoClient.fetchForecast(
                    latitude: target.latitude,
                    longitude: target.longitude,
                    cityName: target.name
                )
                guard !Task.isCancelled else { return }
                self.snapshot = result
                self.errorMessage = nil
                if let encoded = try? JSONEncoder().encode(result) {
                    self.defaults.set(encoded, forKey: Self.cachedSnapshotKey)
                }
                self.onChange?()
            } catch {
                guard !Task.isCancelled else { return }
                self.errorMessage = L10n.text("widgets.weather.error.network")
            }
        }
    }

    private func resolveAutoLocation() async -> WeatherCity? {
        // 1. Try macOS CoreLocation first
        if let location = await locationHelper.requestOneShotLocation() {
            let name = await reverseGeocodeCity(location) ?? L10n.text("widgets.weather.current_location")
            return WeatherCity(
                id: "corelocation",
                name: name,
                region: "",
                country: "",
                latitude: location.coordinate.latitude,
                longitude: location.coordinate.longitude
            )
        }
        // 2. Seamless IP geolocation fallback so it works out of the box
        return await OpenMeteoClient.fetchIPGeoLocation()
    }

    private func reverseGeocodeCity(_ location: CLLocation) async -> String? {
        let geocoder = CLGeocoder()
        let placemarks = try? await geocoder.reverseGeocodeLocation(location)
        let first = placemarks?.first
        return first?.locality ?? first?.subAdministrativeArea ?? first?.administrativeArea
    }

    private func installDemoWeather() {
        snapshot = WeatherSnapshot(
            cityName: L10n.language == .simplifiedChinese ? "上海" : "Shanghai",
            latitude: 31.2304,
            longitude: 121.4737,
            temperatureC: 22.4,
            apparentTemperatureC: 21.8,
            highC: 25.0,
            lowC: 16.0,
            humidityPercent: 54,
            windSpeedKmh: 12.6,
            weatherCode: 1,
            isDay: true,
            hourly: [
                HourlyWeatherPoint(timeISO: "2026-01-01T14:00", hourLabel: "14:00", temperatureC: 24, weatherCode: 0, isDay: true),
                HourlyWeatherPoint(timeISO: "2026-01-01T16:00", hourLabel: "16:00", temperatureC: 23, weatherCode: 2, isDay: true),
                HourlyWeatherPoint(timeISO: "2026-01-01T18:00", hourLabel: "18:00", temperatureC: 20, weatherCode: 2, isDay: false),
                HourlyWeatherPoint(timeISO: "2026-01-01T20:00", hourLabel: "20:00", temperatureC: 18, weatherCode: 0, isDay: false)
            ],
            updatedAt: Date()
        )
    }
}
