import PacerCore
import SwiftUI

/// Compact weather badge for the collapsed island bar and menu bar.
struct CompactWeatherView: View {
    @ObservedObject var weather: WeatherController
    var fontSize: CGFloat = 11.5
    @Environment(\.pacerPreviewPalette) private var previewPalette

    private var palette: PacerPalette { previewPalette ?? .current }

    var body: some View {
        if let snapshot = weather.snapshot {
            HStack(spacing: 3.5) {
                Image(systemName: WMOWeather.symbol(for: snapshot.weatherCode, isDay: snapshot.isDay))
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: fontSize, weight: .medium))
                    .foregroundStyle(WMOWeather.tint(for: snapshot.weatherCode, isDay: snapshot.isDay, lightSurface: palette.isLight))
                Text(weather.unit.formatted(snapshot.temperatureC))
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.primary)
            }
            .fixedSize()
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(snapshot.cityName) \(WMOWeather.description(for: snapshot.weatherCode)) \(weather.unit.formatted(snapshot.temperatureC, includeUnit: true))")
        }
    }
}

// MARK: - Overview Bento Tile

/// Atmospheric NookX glass thumbnail card for the Overview Bento deck (~76pt tall).
struct WeatherOverviewTile: View {
    @ObservedObject var weather: WeatherController
    let openDetail: () -> Void

    @Environment(\.pacerPreviewPalette) private var previewPalette
    @State private var hovered = false

    private var palette: PacerPalette { previewPalette ?? .current }

    var body: some View {
        let currentPalette = palette
        let isLight = currentPalette.isLight

        Button(action: openDetail) {
            VStack(alignment: .leading, spacing: 0) {
                if let snapshot = weather.snapshot {
                    // Top row: glowing SF Symbol + location & condition
                    HStack(alignment: .center, spacing: 6) {
                        WeatherGlowingSymbol(
                            code: snapshot.weatherCode,
                            isDay: snapshot.isDay,
                            size: 16,
                            isLight: isLight,
                            glowScale: 1.55
                        )
                        .frame(width: 22, height: 22)

                        HStack(spacing: 3.5) {
                            Text(snapshot.cityName)
                                .font(.system(size: 11.5, weight: .semibold))
                                .foregroundStyle(currentPalette.primary)
                                .lineLimit(1)
                                .layoutPriority(1)

                            Text("·")
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(currentPalette.tertiary)

                            Text(WMOWeather.description(for: snapshot.weatherCode))
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(currentPalette.secondary)
                                .lineLimit(1)
                        }

                        Spacer(minLength: 0)
                    }

                    Spacer(minLength: 4)

                    // Bottom row: big crisp rounded temperature + subtle H/L range
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(weather.unit.formatted(snapshot.temperatureC))
                            .font(.system(size: 24, weight: .bold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(currentPalette.primary)
                            .lineLimit(1)

                        Spacer(minLength: 4)

                        HStack(spacing: 1.5) {
                            Text(weather.unit.formatted(snapshot.highC))
                                .foregroundStyle(currentPalette.secondary)
                            Text("/")
                                .foregroundStyle(currentPalette.tertiary)
                            Text(weather.unit.formatted(snapshot.lowC))
                                .foregroundStyle(currentPalette.tertiary)
                        }
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .lineLimit(1)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule(style: .continuous)
                                .fill(currentPalette.overlay(isLight ? 0.065 : 0.10))
                                .overlay(
                                    Capsule(style: .continuous)
                                        .strokeBorder(currentPalette.overlay(isLight ? 0.08 : 0.12), lineWidth: 0.5)
                                )
                        )
                    }
                } else {
                    HStack(alignment: .center, spacing: 6) {
                        WeatherGlowingSymbol(
                            code: 1,
                            isDay: true,
                            size: 15,
                            isLight: isLight,
                            glowScale: 1.5
                        )
                        .frame(width: 21, height: 21)

                        Text(L10n.text("widgets.weather.title"))
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(currentPalette.primary)
                            .lineLimit(1)
                    }

                    Spacer(minLength: 4)

                    Text(weather.errorMessage ?? L10n.text("widgets.weather.loading"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(currentPalette.secondary)
                        .lineLimit(1)
                }
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 8.5)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background {
                WeatherSkyBackdrop(
                    snapshot: weather.snapshot,
                    palette: currentPalette,
                    cornerRadius: 13,
                    hovered: hovered,
                    intensity: hovered ? 1.12 : 0.96,
                    glowCenter: UnitPoint(x: 0.14, y: 0.24)
                )
            }
            .contentShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: 0.16), value: hovered)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(tileAccessibilityLabel)
    }

    private var tileAccessibilityLabel: String {
        guard let snapshot = weather.snapshot else {
            return "\(L10n.text("widgets.weather.title")), \(weather.errorMessage ?? L10n.text("widgets.weather.loading"))"
        }
        return "\(snapshot.cityName), \(WMOWeather.description(for: snapshot.weatherCode)), \(weather.unit.formatted(snapshot.temperatureC, includeUnit: true)), \(weather.unit.formatted(snapshot.highC))/\(weather.unit.formatted(snapshot.lowC))"
    }
}

// MARK: - Panoramic Borderless Detail View

/// Wide 3-zone panoramic Nook X / Apple Weather detail view (~720pt wide × ~164pt tall).
/// Features a soft condition-adaptive radial ambient bloom with borderless hero weather,
/// airy 2×2 typographic metrics, and a 4-hour forecast with normalized temperature bars.
struct WeatherDetailView: View {
    @ObservedObject var weather: WeatherController
    var openSettings: () -> Void

    @Environment(\.pacerPreviewPalette) private var previewPalette
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var cityHovered = false

    private var palette: PacerPalette { previewPalette ?? .current }

    var body: some View {
        let currentPalette = palette

        Group {
            if let snapshot = weather.snapshot {
                let atmosphere = WeatherAtmosphere(snapshot: snapshot)

                HStack(alignment: .center, spacing: 12) {
                    heroZone(snapshot: snapshot, atmosphere: atmosphere, palette: currentPalette)
                        .frame(width: 198, alignment: .leading)

                    verticalHairline(palette: currentPalette)

                    metricsZone(snapshot: snapshot, palette: currentPalette)
                        .frame(width: 152, alignment: .leading)

                    verticalHairline(palette: currentPalette)

                    forecastZone(snapshot: snapshot, palette: currentPalette)
                        .frame(minWidth: 0, maxWidth: .infinity, alignment: .leading)
                }
                .frame(height: 148)
                .padding(.leading, 14)
                .padding(.trailing, 10)
                .padding(.top, 8)
                .padding(.bottom, 12)
                .background {
                    WeatherAmbientWash(snapshot: snapshot, palette: currentPalette)
                }
                .accessibilityElement(children: .contain)
            } else {
                emptyCard(palette: currentPalette)
            }
        }
        .padding(.horizontal, IslandMetrics.rowInset)
    }

    // MARK: Zone 1 — Hero Weather

    private func heroZone(
        snapshot: WeatherSnapshot,
        atmosphere: WeatherAtmosphere,
        palette: PacerPalette
    ) -> some View {
        let isLight = palette.isLight
        let lowColor = isLight
            ? Color(red: 0.05, green: 0.52, blue: 0.86)
            : Color(red: 0x5A / 255.0, green: 0xC8 / 255.0, blue: 0xFA / 255.0)
        let highColor = isLight
            ? Color(red: 0.85, green: 0.27, blue: 0.23)
            : Color(red: 0xFF / 255.0, green: 0x69 / 255.0, blue: 0x61 / 255.0)

        return VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .center, spacing: 14) {
                WeatherGlowingSymbol(
                    code: snapshot.weatherCode,
                    isDay: snapshot.isDay,
                    size: 42,
                    isLight: isLight,
                    glowScale: 1.72
                )
                .frame(width: 54, height: 54)

                VStack(alignment: .leading, spacing: 2) {
                    Text(weather.unit.formatted(snapshot.temperatureC))
                        .font(.system(size: 40, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(palette.primary)
                        .lineLimit(1)
                        .minimumScaleFactor(0.78)
                        .fixedSize(horizontal: false, vertical: true)

                    Text(WMOWeather.description(for: snapshot.weatherCode))
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(palette.primary.opacity(isLight ? 0.84 : 0.88))
                        .lineLimit(1)
                        .minimumScaleFactor(0.85)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }

            HStack(alignment: .center, spacing: 8) {
                Button(action: openSettings) {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 9.5, weight: .semibold))
                            .foregroundStyle(atmosphere.accent(isLight: isLight))
                        Text(snapshot.cityName)
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(palette.primary.opacity(isLight ? 0.86 : 0.90))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8.5)
                    .frame(height: 22)
                    .background(
                        Capsule(style: .continuous)
                            .fill(palette.overlay(isLight ? (cityHovered ? 0.11 : 0.065) : (cityHovered ? 0.15 : 0.095)))
                    )
                    .contentShape(Capsule(style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { cityHovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: cityHovered)
                .help(L10n.text("widgets.weather.configure"))

                Spacer(minLength: 2)

                HStack(spacing: 7) {
                    HStack(spacing: 2) {
                        Text("▾")
                            .foregroundStyle(lowColor)
                        Text(weather.unit.formatted(snapshot.lowC))
                            .foregroundStyle(lowColor)
                    }
                    HStack(spacing: 2) {
                        Text("▴")
                            .foregroundStyle(highColor)
                        Text(weather.unit.formatted(snapshot.highC))
                            .foregroundStyle(highColor)
                    }
                }
                .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
                .layoutPriority(1)
            }
        }
    }

    // MARK: Zone 2 — Borderless 2×2 Metrics

    private func metricsZone(snapshot: WeatherSnapshot, palette: PacerPalette) -> some View {
        let isLight = palette.isLight
        let amber = isLight ? Color(red: 0.84, green: 0.48, blue: 0.02) : Color(red: 1.0, green: 0.72, blue: 0.24)
        let sky = isLight ? Color(red: 0.06, green: 0.52, blue: 0.88) : Color(red: 0.35, green: 0.78, blue: 1.0)
        let mint = isLight ? Color(red: 0.05, green: 0.62, blue: 0.50) : Color(red: 0.34, green: 0.88, blue: 0.74)
        let coral = isLight ? Color(red: 0.86, green: 0.28, blue: 0.24) : Color(red: 1.0, green: 0.46, blue: 0.42)

        let lowText = weather.unit.formatted(snapshot.lowC)
        let highText = weather.unit.formatted(snapshot.highC)

        return VStack(alignment: .leading, spacing: 15) {
            HStack(alignment: .top, spacing: 10) {
                WeatherStatItem(
                    symbol: "thermometer.medium",
                    label: WeatherDetailCopy.feelsLike,
                    value: weather.unit.formatted(snapshot.apparentTemperatureC),
                    unitSuffix: nil,
                    accent: amber,
                    palette: palette
                )
                WeatherStatItem(
                    symbol: "humidity.fill",
                    label: WeatherDetailCopy.humidity,
                    value: "\(snapshot.humidityPercent)%",
                    unitSuffix: nil,
                    accent: sky,
                    palette: palette
                )
            }

            HStack(alignment: .top, spacing: 10) {
                WeatherStatItem(
                    symbol: "wind",
                    label: WeatherDetailCopy.wind,
                    value: String(format: "%.0f", snapshot.windSpeedKmh),
                    unitSuffix: "km/h",
                    accent: mint,
                    palette: palette
                )
                WeatherStatItem(
                    symbol: "arrow.up.arrow.down",
                    label: WeatherDetailCopy.tempRange,
                    value: "\(lowText)~\(highText)",
                    unitSuffix: nil,
                    accent: coral,
                    palette: palette
                )
            }
        }
    }

    // MARK: Zone 3 — Panoramic 4-Hour Forecast + Mini Actions

    private func forecastZone(snapshot: WeatherSnapshot, palette: PacerPalette) -> some View {
        let points = Array(snapshot.hourly.prefix(4))
        let minTemp = points.map(\.temperatureC).min() ?? snapshot.lowC
        let maxTemp = points.map(\.temperatureC).max() ?? snapshot.highC

        return VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .center, spacing: 6) {
                Text(WeatherDetailCopy.forecast)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)

                Spacer(minLength: 8)

                HStack(spacing: 6) {
                    WeatherCircularActionButton(
                        symbol: "arrow.clockwise",
                        help: L10n.text("common.refresh"),
                        isLoading: weather.isRefreshing,
                        palette: palette
                    ) {
                        weather.refresh(force: true)
                    }

                    WeatherCircularActionButton(
                        symbol: "location.magnifyingglass",
                        help: L10n.text("widgets.weather.configure"),
                        isLoading: false,
                        palette: palette,
                        action: openSettings
                    )
                }
            }
            .frame(height: 22)

            if points.isEmpty {
                Text(WeatherDetailCopy.noHourlyForecast)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.tertiary)
                    .frame(maxWidth: .infinity, minHeight: 84, alignment: .center)
            } else {
                HStack(alignment: .center, spacing: 6) {
                    ForEach(Array(points.enumerated()), id: \.element.id) { index, point in
                        WeatherHourlyColumn(
                            point: point,
                            unit: weather.unit,
                            minTempC: minTemp,
                            maxTempC: maxTemp,
                            isFirstSlot: index == 0,
                            palette: palette
                        )
                    }
                }
                .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .padding(.vertical, 4)
    }

    // MARK: Dividers & Empty State

    private func verticalHairline(palette: PacerPalette) -> some View {
        let isLight = palette.isLight
        return LinearGradient(
            colors: [
                .clear,
                palette.overlay(isLight ? 0.12 : 0.14),
                .clear
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 1)
        .padding(.vertical, 16)
    }

    private func emptyCard(palette: PacerPalette) -> some View {
        let isLight = palette.isLight

        return HStack(spacing: 14) {
            WeatherGlowingSymbol(
                code: 1,
                isDay: true,
                size: 32,
                isLight: isLight,
                glowScale: 1.75
            )
            .frame(width: 52, height: 52)

            VStack(alignment: .leading, spacing: 3) {
                Text(L10n.text("widgets.weather.title"))
                    .font(.system(size: 14, weight: .semibold))
                    .foregroundStyle(palette.primary)
                Text(weather.errorMessage ?? L10n.text("widgets.weather.loading"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(2)
            }

            Spacer(minLength: 8)

            HStack(spacing: 7) {
                WeatherCircularActionButton(
                    symbol: "arrow.clockwise",
                    help: L10n.text("common.refresh"),
                    isLoading: weather.isRefreshing,
                    palette: palette
                ) {
                    weather.refresh(force: true)
                }

                Button(action: openSettings) {
                    HStack(spacing: 4) {
                        Image(systemName: "mappin.and.ellipse")
                            .font(.system(size: 10, weight: .semibold))
                        Text(L10n.text("widgets.weather.configure"))
                            .font(.system(size: 11.5, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 12)
                    .frame(height: 26)
                    .background(
                        Capsule(style: .continuous)
                            .fill(
                                LinearGradient(
                                    colors: [
                                        Color(red: 0.20, green: 0.60, blue: 0.98),
                                        Color(red: 0.14, green: 0.48, blue: 0.92)
                                    ],
                                    startPoint: .top,
                                    endPoint: .bottom
                                )
                            )
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.vertical, 18)
        .background {
            WeatherAmbientWash(snapshot: nil, palette: palette)
        }
    }
}

/// Backward-compatible alias if any caller still refers to `WeatherPanelSection`.
typealias WeatherPanelSection = WeatherDetailView

// MARK: - Localized Labels

private enum WeatherDetailCopy {
    private static var isChinese: Bool { L10n.language == .simplifiedChinese }

    static var feelsLike: String { isChinese ? "体感" : "Feels Like" }
    static var humidity: String { isChinese ? "湿度" : "Humidity" }
    static var wind: String { isChinese ? "风速" : "Wind" }
    static var tempRange: String { isChinese ? "今日温差" : "Range" }
    static var forecast: String { isChinese ? "未来预报" : "Forecast" }
    static var noHourlyForecast: String { isChinese ? "暂无逐小时预报" : "No hourly forecast" }
}

// MARK: - Atmospheric Sky Palette & Backdrop

private struct WeatherAtmosphere: Sendable {
    let darkStops: [Color]
    let lightStops: [Color]
    let darkGlow: Color
    let lightGlow: Color
    let darkAccent: Color
    let lightAccent: Color
    let showStars: Bool

    init(snapshot: WeatherSnapshot?) {
        guard let snapshot else {
            self.darkStops = [
                Color(red: 0.16, green: 0.56, blue: 0.96),
                Color(red: 0.22, green: 0.44, blue: 0.86),
                Color(red: 0.14, green: 0.24, blue: 0.54)
            ]
            self.lightStops = [
                Color(red: 0.36, green: 0.72, blue: 0.99),
                Color(red: 0.58, green: 0.78, blue: 0.98),
                Color(red: 0.82, green: 0.88, blue: 0.98)
            ]
            self.darkGlow = Color(red: 0.36, green: 0.74, blue: 1.0)
            self.lightGlow = Color(red: 0.30, green: 0.66, blue: 0.98)
            self.darkAccent = Color(red: 0.46, green: 0.78, blue: 1.0)
            self.lightAccent = Color(red: 0.12, green: 0.46, blue: 0.84)
            self.showStars = false
            return
        }

        switch snapshot.weatherCode {
        case 0, 1:
            if snapshot.isDay {
                // Warm golden-blue sunlit sky
                self.darkStops = [
                    Color(red: 0.18, green: 0.60, blue: 0.98),
                    Color(red: 0.26, green: 0.54, blue: 0.86),
                    Color(red: 0.98, green: 0.68, blue: 0.26)
                ]
                self.lightStops = [
                    Color(red: 0.34, green: 0.72, blue: 0.99),
                    Color(red: 0.64, green: 0.84, blue: 0.99),
                    Color(red: 1.00, green: 0.82, blue: 0.48)
                ]
                self.darkGlow = Color(red: 1.0, green: 0.80, blue: 0.32)
                self.lightGlow = Color(red: 0.98, green: 0.72, blue: 0.18)
                self.darkAccent = Color(red: 1.0, green: 0.82, blue: 0.38)
                self.lightAccent = Color(red: 0.78, green: 0.48, blue: 0.04)
                self.showStars = false
            } else {
                // Deep starry indigo night
                self.darkStops = [
                    Color(red: 0.15, green: 0.22, blue: 0.58),
                    Color(red: 0.24, green: 0.24, blue: 0.66),
                    Color(red: 0.40, green: 0.24, blue: 0.72)
                ]
                self.lightStops = [
                    Color(red: 0.44, green: 0.54, blue: 0.92),
                    Color(red: 0.62, green: 0.66, blue: 0.95),
                    Color(red: 0.78, green: 0.76, blue: 0.96)
                ]
                self.darkGlow = Color(red: 0.58, green: 0.70, blue: 1.0)
                self.lightGlow = Color(red: 0.46, green: 0.56, blue: 0.94)
                self.darkAccent = Color(red: 0.68, green: 0.78, blue: 1.0)
                self.lightAccent = Color(red: 0.26, green: 0.34, blue: 0.76)
                self.showStars = true
            }

        case 2:
            if snapshot.isDay {
                self.darkStops = [
                    Color(red: 0.22, green: 0.56, blue: 0.92),
                    Color(red: 0.36, green: 0.54, blue: 0.76),
                    Color(red: 0.78, green: 0.66, blue: 0.48)
                ]
                self.lightStops = [
                    Color(red: 0.42, green: 0.72, blue: 0.96),
                    Color(red: 0.68, green: 0.80, blue: 0.92),
                    Color(red: 0.92, green: 0.86, blue: 0.74)
                ]
                self.darkGlow = Color(red: 0.98, green: 0.80, blue: 0.44)
                self.lightGlow = Color(red: 0.92, green: 0.68, blue: 0.24)
                self.darkAccent = Color(red: 0.96, green: 0.80, blue: 0.46)
                self.lightAccent = Color(red: 0.20, green: 0.48, blue: 0.78)
                self.showStars = false
            } else {
                self.darkStops = [
                    Color(red: 0.16, green: 0.26, blue: 0.52),
                    Color(red: 0.24, green: 0.32, blue: 0.58),
                    Color(red: 0.34, green: 0.36, blue: 0.60)
                ]
                self.lightStops = [
                    Color(red: 0.48, green: 0.58, blue: 0.82),
                    Color(red: 0.66, green: 0.72, blue: 0.88),
                    Color(red: 0.80, green: 0.82, blue: 0.92)
                ]
                self.darkGlow = Color(red: 0.62, green: 0.72, blue: 0.96)
                self.lightGlow = Color(red: 0.50, green: 0.60, blue: 0.86)
                self.darkAccent = Color(red: 0.68, green: 0.78, blue: 0.98)
                self.lightAccent = Color(red: 0.28, green: 0.38, blue: 0.68)
                self.showStars = false
            }

        case 3, 45, 48:
            // Serene slate-teal overcast / mist
            self.darkStops = [
                Color(red: 0.20, green: 0.44, blue: 0.56),
                Color(red: 0.28, green: 0.40, blue: 0.54),
                Color(red: 0.42, green: 0.52, blue: 0.62)
            ]
            self.lightStops = [
                Color(red: 0.48, green: 0.68, blue: 0.78),
                Color(red: 0.68, green: 0.78, blue: 0.85),
                Color(red: 0.82, green: 0.87, blue: 0.91)
            ]
            self.darkGlow = Color(red: 0.62, green: 0.80, blue: 0.90)
            self.lightGlow = Color(red: 0.44, green: 0.64, blue: 0.76)
            self.darkAccent = Color(red: 0.66, green: 0.84, blue: 0.94)
            self.lightAccent = Color(red: 0.22, green: 0.46, blue: 0.58)
            self.showStars = false

        case 51...67, 80...82:
            // Serene slate-teal to rain-cyan
            self.darkStops = [
                Color(red: 0.10, green: 0.40, blue: 0.58),
                Color(red: 0.14, green: 0.52, blue: 0.78),
                Color(red: 0.18, green: 0.66, blue: 0.78)
            ]
            self.lightStops = [
                Color(red: 0.30, green: 0.66, blue: 0.84),
                Color(red: 0.50, green: 0.78, blue: 0.92),
                Color(red: 0.72, green: 0.88, blue: 0.95)
            ]
            self.darkGlow = Color(red: 0.34, green: 0.78, blue: 0.98)
            self.lightGlow = Color(red: 0.20, green: 0.62, blue: 0.88)
            self.darkAccent = Color(red: 0.42, green: 0.82, blue: 1.0)
            self.lightAccent = Color(red: 0.10, green: 0.48, blue: 0.74)
            self.showStars = false

        case 71...77, 85...86:
            // Glacial snow frost
            self.darkStops = [
                Color(red: 0.26, green: 0.52, blue: 0.80),
                Color(red: 0.42, green: 0.68, blue: 0.90),
                Color(red: 0.66, green: 0.84, blue: 0.98)
            ]
            self.lightStops = [
                Color(red: 0.50, green: 0.76, blue: 0.96),
                Color(red: 0.72, green: 0.88, blue: 0.98),
                Color(red: 0.88, green: 0.94, blue: 0.99)
            ]
            self.darkGlow = Color(red: 0.74, green: 0.90, blue: 1.0)
            self.lightGlow = Color(red: 0.42, green: 0.74, blue: 0.96)
            self.darkAccent = Color(red: 0.76, green: 0.91, blue: 1.0)
            self.lightAccent = Color(red: 0.18, green: 0.52, blue: 0.80)
            self.showStars = false

        case 95...99:
            // Storm indigo with subtle amber lightning accent
            self.darkStops = [
                Color(red: 0.22, green: 0.18, blue: 0.54),
                Color(red: 0.36, green: 0.26, blue: 0.68),
                Color(red: 0.86, green: 0.58, blue: 0.22)
            ]
            self.lightStops = [
                Color(red: 0.48, green: 0.44, blue: 0.80),
                Color(red: 0.66, green: 0.62, blue: 0.88),
                Color(red: 0.90, green: 0.78, blue: 0.56)
            ]
            self.darkGlow = Color(red: 0.98, green: 0.74, blue: 0.28)
            self.lightGlow = Color(red: 0.84, green: 0.58, blue: 0.14)
            self.darkAccent = Color(red: 1.0, green: 0.78, blue: 0.32)
            self.lightAccent = Color(red: 0.62, green: 0.42, blue: 0.08)
            self.showStars = false

        default:
            self.darkStops = [
                Color(red: 0.20, green: 0.50, blue: 0.84),
                Color(red: 0.30, green: 0.48, blue: 0.74),
                Color(red: 0.42, green: 0.54, blue: 0.72)
            ]
            self.lightStops = [
                Color(red: 0.44, green: 0.70, blue: 0.94),
                Color(red: 0.66, green: 0.80, blue: 0.92),
                Color(red: 0.82, green: 0.88, blue: 0.94)
            ]
            self.darkGlow = Color(red: 0.54, green: 0.78, blue: 0.98)
            self.lightGlow = Color(red: 0.36, green: 0.64, blue: 0.88)
            self.darkAccent = Color(red: 0.58, green: 0.80, blue: 1.0)
            self.lightAccent = Color(red: 0.18, green: 0.48, blue: 0.78)
            self.showStars = false
        }
    }

    func stops(isLight: Bool) -> [Color] { isLight ? lightStops : darkStops }
    func glow(isLight: Bool) -> Color { isLight ? lightGlow : darkGlow }
    func accent(isLight: Bool) -> Color { isLight ? lightAccent : darkAccent }
}

/// Borderless panoramic radial bloom behind `WeatherDetailView` that fades seamlessly into the island canvas.
private struct WeatherAmbientWash: View {
    let snapshot: WeatherSnapshot?
    let palette: PacerPalette

    var body: some View {
        let isLight = palette.isLight
        let atmosphere = WeatherAtmosphere(snapshot: snapshot)
        let skyColors = atmosphere.stops(isLight: isLight)
        let glowColor = atmosphere.glow(isLight: isLight)

        ZStack {
            RadialGradient(
                colors: [
                    glowColor.opacity(isLight ? 0.14 : 0.20),
                    skyColors[0].opacity(isLight ? 0.06 : 0.10),
                    .clear
                ],
                center: UnitPoint(x: 0.14, y: 0.44),
                startRadius: 6,
                endRadius: 230
            )

            RadialGradient(
                colors: [
                    skyColors[2].opacity(isLight ? 0.06 : 0.11),
                    skyColors[1].opacity(isLight ? 0.03 : 0.05),
                    .clear
                ],
                center: UnitPoint(x: 0.78, y: 0.50),
                startRadius: 10,
                endRadius: 270
            )

            if atmosphere.showStars && !isLight {
                WeatherStarfieldOverlay()
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct WeatherSkyBackdrop: View {
    let snapshot: WeatherSnapshot?
    let palette: PacerPalette
    let cornerRadius: CGFloat
    var hovered: Bool = false
    var intensity: Double = 1.0
    var glowCenter: UnitPoint = UnitPoint(x: 0.14, y: 0.24)

    var body: some View {
        let isLight = palette.isLight
        let atmosphere = WeatherAtmosphere(snapshot: snapshot)
        let skyColors = atmosphere.stops(isLight: isLight)
        let glowColor = atmosphere.glow(isLight: isLight)
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)

        let topOpacity = (isLight ? 0.22 : 0.34) * intensity
        let midOpacity = (isLight ? 0.15 : 0.22) * intensity
        let bottomOpacity = (isLight ? 0.11 : 0.18) * intensity

        ZStack {
            // Base frosted glass wash
            shape
                .fill(palette.overlay(isLight ? (hovered ? 0.06 : 0.045) : (hovered ? 0.09 : 0.06)))

            // Multi-stop condition-adaptive atmospheric sky gradient
            LinearGradient(
                stops: [
                    .init(color: skyColors[0].opacity(topOpacity), location: 0.0),
                    .init(color: skyColors[1].opacity(midOpacity), location: 0.52),
                    .init(color: skyColors[2].opacity(bottomOpacity), location: 1.0)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            // Soft atmospheric radial aura behind the weather symbol
            RadialGradient(
                colors: [
                    glowColor.opacity((isLight ? 0.20 : 0.28) * intensity),
                    glowColor.opacity((isLight ? 0.06 : 0.09) * intensity),
                    .clear
                ],
                center: glowCenter,
                startRadius: 2,
                endRadius: cornerRadius > 14 ? 170 : 96
            )

            // Subtle starry night sparkles on dark clear-night cards
            if atmosphere.showStars && !isLight {
                WeatherStarfieldOverlay()
            }

            // Soft top liquid-glass specular sheen
            LinearGradient(
                stops: [
                    .init(color: Color.white.opacity(isLight ? 0.44 : 0.11), location: 0.0),
                    .init(color: Color.white.opacity(isLight ? 0.12 : 0.025), location: 0.18),
                    .init(color: .clear, location: 0.45)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
        }
        .clipShape(shape)
        .overlay {
            // Top-lit specular highlight border
            shape
                .strokeBorder(
                    LinearGradient(
                        stops: [
                            .init(
                                color: Color.white.opacity(
                                    isLight
                                        ? (hovered ? 0.85 : 0.72)
                                        : (hovered ? 0.34 : 0.24)
                                ),
                                location: 0.0
                            ),
                            .init(
                                color: palette.overlay(
                                    isLight
                                        ? (hovered ? 0.14 : 0.10)
                                        : (hovered ? 0.16 : 0.10)
                                ),
                                location: 0.45
                            ),
                            .init(
                                color: palette.overlay(
                                    isLight
                                        ? (hovered ? 0.18 : 0.13)
                                        : (hovered ? 0.10 : 0.06)
                                ),
                                location: 1.0
                            )
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    ),
                    lineWidth: hovered ? 0.95 : 0.8
                )
        }
    }
}

private struct WeatherStarfieldOverlay: View {
    private struct StarPoint: Sendable {
        let x: CGFloat
        let y: CGFloat
        let size: CGFloat
        let opacity: Double
    }

    var body: some View {
        let stars: [StarPoint] = [
            StarPoint(x: 0.28, y: 0.18, size: 1.8, opacity: 0.46),
            StarPoint(x: 0.41, y: 0.28, size: 1.3, opacity: 0.34),
            StarPoint(x: 0.56, y: 0.14, size: 2.0, opacity: 0.52),
            StarPoint(x: 0.69, y: 0.25, size: 1.4, opacity: 0.38),
            StarPoint(x: 0.84, y: 0.16, size: 1.6, opacity: 0.44),
            StarPoint(x: 0.91, y: 0.36, size: 1.2, opacity: 0.30)
        ]

        Canvas { context, size in
            for star in stars {
                let rect = CGRect(
                    x: size.width * star.x - star.size / 2,
                    y: size.height * star.y - star.size / 2,
                    width: star.size,
                    height: star.size
                )
                context.fill(Path(ellipseIn: rect), with: .color(.white.opacity(star.opacity)))
            }
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// MARK: - Glowing Weather Symbol

private struct WeatherGlowingSymbol: View {
    let code: Int
    let isDay: Bool
    let size: CGFloat
    let isLight: Bool
    var glowScale: CGFloat = 1.65

    var body: some View {
        let symbolName = WMOWeather.symbol(for: code, isDay: isDay)
        let tint = symbolTint
        let glow = glowColor

        ZStack {
            Circle()
                .fill(
                    RadialGradient(
                        colors: [
                            glow.opacity(isLight ? 0.32 : 0.42),
                            glow.opacity(isLight ? 0.10 : 0.14),
                            .clear
                        ],
                        center: .center,
                        startRadius: 1,
                        endRadius: size * glowScale * 0.55
                    )
                )
                .frame(width: size * glowScale, height: size * glowScale)

            if usesHierarchicalRendering {
                Image(systemName: symbolName)
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(tint)
                    .shadow(
                        color: isLight ? Color.black.opacity(0.10) : glow.opacity(0.32),
                        radius: isLight ? 2 : size * 0.18,
                        x: 0,
                        y: 1
                    )
            } else {
                Image(systemName: symbolName)
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: size, weight: .medium))
                    .foregroundStyle(tint)
                    .shadow(
                        color: isLight ? Color.black.opacity(0.18) : glow.opacity(0.34),
                        radius: isLight ? 2.5 : size * 0.20,
                        x: 0,
                        y: 1
                    )
            }
        }
        .accessibilityHidden(true)
    }

    /// Pure cloud, fog, snow, and clear-night moon glyphs read sharpest in hierarchical rendering,
    /// especially on Light Liquid Glass where pure white multicolor clouds can lose contrast.
    private var usesHierarchicalRendering: Bool {
        switch code {
        case 0:
            return !isDay
        case 3, 45, 48, 71...77, 85...86:
            return true
        default:
            return false
        }
    }

    private var symbolTint: Color {
        switch code {
        case 0 where !isDay:
            return isLight ? Color(red: 0.28, green: 0.36, blue: 0.80) : Color(red: 0.72, green: 0.80, blue: 1.0)
        case 3, 45, 48:
            return isLight ? Color(red: 0.32, green: 0.44, blue: 0.56) : Color(red: 0.84, green: 0.90, blue: 0.96)
        case 71...77, 85...86:
            return isLight ? Color(red: 0.20, green: 0.54, blue: 0.82) : Color(red: 0.78, green: 0.92, blue: 1.0)
        default:
            return WMOWeather.tint(for: code, isDay: isDay, lightSurface: isLight)
        }
    }

    private var glowColor: Color {
        switch code {
        case 0, 1:
            return isDay
                ? Color(red: 1.0, green: 0.78, blue: 0.26)
                : Color(red: 0.56, green: 0.68, blue: 1.0)
        case 2:
            return isDay
                ? Color(red: 0.98, green: 0.78, blue: 0.38)
                : Color(red: 0.58, green: 0.70, blue: 0.96)
        case 51...67, 80...82:
            return Color(red: 0.28, green: 0.76, blue: 0.98)
        case 71...77, 85...86:
            return Color(red: 0.62, green: 0.88, blue: 1.0)
        case 95...99:
            return Color(red: 1.0, green: 0.74, blue: 0.26)
        default:
            return isLight ? Color(red: 0.42, green: 0.62, blue: 0.78) : Color(red: 0.68, green: 0.82, blue: 0.94)
        }
    }
}

// MARK: - Detail Supporting Subviews

private struct WeatherStatItem: View {
    let symbol: String
    let label: String
    let value: String
    let unitSuffix: String?
    let accent: Color
    let palette: PacerPalette

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack(spacing: 4) {
                Image(systemName: symbol)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(accent)
                    .frame(width: 11)
                Text(label)
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(1)
            }

            HStack(alignment: .firstTextBaseline, spacing: 2) {
                Text(value)
                    .font(.system(size: 14, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(palette.primary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)

                if let unitSuffix {
                    Text(unitSuffix)
                        .font(.system(size: 9.5, weight: .medium, design: .rounded))
                        .foregroundStyle(palette.tertiary)
                        .lineLimit(1)
                        .fixedSize()
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

private struct WeatherHourlyColumn: View {
    let point: HourlyWeatherPoint
    let unit: WeatherTemperatureUnit
    let minTempC: Double
    let maxTempC: Double
    let isFirstSlot: Bool
    let palette: PacerPalette

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var normalizedLevel: Double {
        let span = maxTempC - minTempC
        guard span > 0.2 else { return 0.5 }
        return min(1, max(0, (point.temperatureC - minTempC) / span))
    }

    var body: some View {
        let isLight = palette.isLight
        let trackHeight: CGFloat = 22
        let minBarHeight: CGFloat = 6
        let fillHeight = minBarHeight + (trackHeight - minBarHeight) * CGFloat(normalizedLevel)

        let warmColor = isLight
            ? Color(red: 0.92, green: 0.34, blue: 0.26)
            : Color(red: 1.0, green: 0.44, blue: 0.38)
        let midColor = isLight
            ? Color(red: 0.92, green: 0.62, blue: 0.14)
            : Color(red: 1.0, green: 0.74, blue: 0.28)
        let coolColor = isLight
            ? Color(red: 0.12, green: 0.56, blue: 0.90)
            : Color(red: 0x5A / 255.0, green: 0xC8 / 255.0, blue: 0xFA / 255.0)

        VStack(spacing: 4.5) {
            Text(point.hourLabel)
                .font(.system(size: 10, weight: isFirstSlot ? .semibold : .medium))
                .monospacedDigit()
                .foregroundStyle(
                    hovered || isFirstSlot
                        ? palette.primary.opacity(isLight ? 0.84 : 0.88)
                        : palette.secondary
                )
                .lineLimit(1)

            WeatherGlowingSymbol(
                code: point.weatherCode,
                isDay: point.isDay,
                size: 17,
                isLight: isLight,
                glowScale: 1.5
            )
            .frame(width: 26, height: 22)

            Text(unit.formatted(point.temperatureC))
                .font(.system(size: 12.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(palette.primary)
                .lineLimit(1)

            ZStack(alignment: .bottom) {
                Capsule(style: .continuous)
                    .fill(palette.overlay(isLight ? 0.08 : 0.12))
                    .frame(width: 5, height: trackHeight)

                LinearGradient(
                    colors: [warmColor, midColor, coolColor],
                    startPoint: .top,
                    endPoint: .bottom
                )
                .frame(width: 5, height: trackHeight)
                .mask(alignment: .bottom) {
                    Capsule(style: .continuous)
                        .frame(width: 5, height: fillHeight)
                }
                .shadow(
                    color: (normalizedLevel > 0.55 ? warmColor : coolColor)
                        .opacity(isLight ? 0.16 : (hovered ? 0.42 : 0.26)),
                    radius: hovered ? 4 : 2.5,
                    x: 0,
                    y: 0
                )
            }
            .padding(.top, 1)
        }
        .padding(.vertical, 5)
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(hovered ? palette.overlay(isLight ? 0.055 : 0.08) : .clear)
        )
        .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .onHover { hovered = $0 }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
    }
}

private struct WeatherCircularActionButton: View {
    let symbol: String
    let help: String
    let isLoading: Bool
    let palette: PacerPalette
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    var body: some View {
        let isLight = palette.isLight

        Group {
            if isLoading {
                ProgressView()
                    .controlSize(.mini)
                    .scaleEffect(0.72)
                    .frame(width: 24, height: 24)
                    .background(
                        Circle().fill(palette.overlay(isLight ? 0.06 : 0.09))
                    )
            } else {
                Button(action: action) {
                    Image(systemName: symbol)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(hovered ? palette.primary : palette.secondary)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(palette.overlay(isLight ? (hovered ? 0.12 : 0.06) : (hovered ? 0.16 : 0.085)))
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { hovered = $0 }
                .animation(reduceMotion ? nil : .easeOut(duration: 0.14), value: hovered)
                .help(help)
                .accessibilityLabel(help)
            }
        }
    }
}
