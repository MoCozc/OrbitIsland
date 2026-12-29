import Foundation
import XCTest
@testable import PacerIsland
import PacerTestSupport

@MainActor
final class WidgetsTests: XCTestCase {
    func testLRCParserParsesTimestampsTranslationsAndMultiTags() {
        let lrc = """
        [ti:Sample]
        [00:05.50]First line
        [00:12.250][01:02.00]Chorus line
        [00:20.00]Second line
        """
        let tlyric = """
        [00:05.52]第一句翻译
        [00:20.10]第二句翻译
        """
        let lines = LRCParser.parse(lrc: lrc, translation: tlyric)
        XCTAssertEqual(lines.count, 4)
        XCTAssertEqual(lines[0].text, "First line")
        XCTAssertEqual(lines[0].translation, "第一句翻译")
        XCTAssertEqual(lines[0].time, 5.5, accuracy: 0.01)
        XCTAssertEqual(lines[1].text, "Chorus line")
        XCTAssertEqual(lines[1].time, 12.25, accuracy: 0.01)
        XCTAssertEqual(lines[2].text, "Second line")
        XCTAssertEqual(lines[2].translation, "第二句翻译")
        XCTAssertEqual(lines[3].text, "Chorus line")
        XCTAssertEqual(lines[3].time, 62.0, accuracy: 0.01)

        XCTAssertNil(LRCParser.activeIndex(in: lines, at: 2.0))
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 5.5), 0)
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 15.0), 1)
        XCTAssertEqual(LRCParser.activeIndex(in: lines, at: 70.0), 3)
    }

    func testMusicPlayerFilterModes() {
        XCTAssertTrue(MusicPlayerFilter.neteaseOnly.allows(bundleIdentifier: "com.netease.163music"))
        XCTAssertFalse(MusicPlayerFilter.neteaseOnly.allows(bundleIdentifier: "com.apple.Music"))
        XCTAssertTrue(MusicPlayerFilter.musicApps.allows(bundleIdentifier: "com.netease.163music"))
        XCTAssertTrue(MusicPlayerFilter.musicApps.allows(bundleIdentifier: "com.apple.Music"))
        XCTAssertTrue(MusicPlayerFilter.musicApps.allows(bundleIdentifier: "com.spotify.client"))
        XCTAssertFalse(MusicPlayerFilter.musicApps.allows(bundleIdentifier: "com.google.Chrome"))
        XCTAssertTrue(MusicPlayerFilter.allMedia.allows(bundleIdentifier: "com.google.Chrome"))
    }

    func testOpenMeteoForecastParsingAndUnitConversion() throws {
        let payload = """
        {
          "current": {
            "time": "2026-12-29T10:00",
            "temperature_2m": 10.0,
            "relative_humidity_2m": 62,
            "apparent_temperature": 8.5,
            "is_day": 1,
            "weather_code": 2,
            "wind_speed_10m": 14.2
          },
          "hourly": {
            "time": [
              "2026-12-29T10:00",
              "2026-12-29T11:00",
              "2026-12-29T12:00",
              "2026-12-29T13:00",
              "2026-12-29T14:00",
              "2026-12-29T15:00",
              "2026-12-29T16:00",
              "2026-12-29T17:00"
            ],
            "temperature_2m": [10, 11, 12, 13, 14, 13, 12, 11],
            "weather_code": [2, 1, 0, 0, 1, 2, 3, 3],
            "is_day": [1, 1, 1, 1, 1, 1, 1, 0]
          },
          "daily": {
            "weather_code": [2],
            "temperature_2m_max": [15.0],
            "temperature_2m_min": [4.0]
          }
        }
        """
        let snapshot = try OpenMeteoClient.parseForecast(
            data: Data(payload.utf8),
            latitude: 31.23,
            longitude: 121.47,
            cityName: "Shanghai"
        )
        XCTAssertEqual(snapshot.cityName, "Shanghai")
        XCTAssertEqual(snapshot.temperatureC, 10.0, accuracy: 0.01)
        XCTAssertEqual(snapshot.highC, 15.0, accuracy: 0.01)
        XCTAssertEqual(snapshot.lowC, 4.0, accuracy: 0.01)
        XCTAssertEqual(snapshot.humidityPercent, 62)
        XCTAssertEqual(snapshot.hourly.count, 4)
        XCTAssertEqual(snapshot.hourly.first?.hourLabel, "11:00")

        XCTAssertEqual(WeatherTemperatureUnit.celsius.formatted(10.0, includeUnit: true), "10°C")
        XCTAssertEqual(WeatherTemperatureUnit.fahrenheit.formatted(10.0, includeUnit: true), "50°F")
        XCTAssertEqual(WMOWeather.symbol(for: 0, isDay: true), "sun.max.fill")
        XCTAssertEqual(WMOWeather.symbol(for: 0, isDay: false), "moon.stars.fill")
    }

    func testTodoStorePersistsCRUDAndCompletionState() throws {
        let suite = testDefaultsName("WidgetsTests.todo")
        defer { removeTestDefaults(suite) }
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("pacer-todo-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }
        let fileURL = tempDir.appendingPathComponent("todos.json")

        let store = TodoStore(defaults: defaults, fileURL: fileURL)
        XCTAssertTrue(store.items.isEmpty)

        let first = try XCTUnwrap(store.add("  Buy coffee  "))
        let second = try XCTUnwrap(store.add("Ship release"))
        XCTAssertEqual(first.title, "Buy coffee")
        XCTAssertEqual(store.openCount, 2)
        XCTAssertNil(store.add("   "))

        store.toggle(first.id)
        XCTAssertEqual(store.openCount, 1)
        XCTAssertEqual(store.completedCount, 1)
        XCTAssertEqual(store.displayedItems.first?.id, second.id, "Open items sort above completed items")

        store.update(second.id, title: "Ship v4.11 custom")
        XCTAssertEqual(store.items.first { $0.id == second.id }?.title, "Ship v4.11 custom")

        // Reload from disk to verify persistence
        let reloaded = TodoStore(defaults: defaults, fileURL: fileURL)
        XCTAssertEqual(reloaded.items.count, 2)
        XCTAssertEqual(reloaded.openCount, 1)
        XCTAssertEqual(reloaded.completedCount, 1)

        reloaded.clearCompleted()
        XCTAssertEqual(reloaded.items.count, 1)
        reloaded.delete(second.id)
        XCTAssertTrue(reloaded.items.isEmpty)
    }
}
