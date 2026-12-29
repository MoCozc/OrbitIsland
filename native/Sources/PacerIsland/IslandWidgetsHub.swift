import AppKit
import PacerCore
import SwiftUI

// MARK: - Expanded Panel Tabs

/// Top-level tabs for the expanded Dynamic Island panel (Nook X panoramic chrome).
enum ExpandedPanelTab: String, CaseIterable, Identifiable, Hashable {
    case overview
    case ai
    case music
    case weather
    case calendar
    case todo
    case focus
    case shelf

    var id: String { rawValue }

    var title: String {
        let isZH = L10n.language == .simplifiedChinese
        switch self {
        case .overview: return isZH ? "环屿" : "OrbitIsland"
        case .ai: return isZH ? "AI 任务" : "AI Tasks"
        case .music: return L10n.text("widgets.tab.music")
        case .weather: return L10n.text("widgets.tab.weather")
        case .calendar: return isZH ? "日历" : "Calendar"
        case .todo: return L10n.text("widgets.tab.todo")
        case .focus: return isZH ? "专注" : "Focus"
        case .shelf: return isZH ? "暂存" : "Shelf"
        }
    }

    func symbol(selected: Bool) -> String {
        switch self {
        case .overview: return selected ? "square.grid.2x2.fill" : "square.grid.2x2"
        case .ai: return "sparkles"
        case .music: return "music.note"
        case .weather: return "cloud.sun.fill"
        case .calendar: return "calendar"
        case .todo: return "checklist"
        case .focus: return "timer"
        case .shelf: return selected ? "tray.and.arrow.down.fill" : "tray.and.arrow.down"
        }
    }
}

// MARK: - Nook X Theme Accents

@MainActor
private enum NookXPalette {
    static var isLight: Bool { PacerPalette.light }
    static var isZH: Bool { L10n.language == .simplifiedChinese }

    /// Warm amber-orange for clock minutes and active weekday header (#FF9F0A on dark).
    static var clockAmber: Color {
        isLight
            ? Color(red: 0.86, green: 0.48, blue: 0.0)
            : Color(red: 1.0, green: 0.624, blue: 0.039)
    }

    /// Soft coral-rose for weather condition line (#F59E9E on dark).
    static var weatherConditionTint: Color {
        isLight
            ? Color(red: 0.66, green: 0.31, blue: 0.34)
            : Color(red: 0.961, green: 0.620, blue: 0.620)
    }

    /// Cool sky blue for daily low temperature (#5AC8FA on dark).
    static var tempLowTint: Color {
        isLight
            ? Color(red: 0.04, green: 0.46, blue: 0.84)
            : Color(red: 0.353, green: 0.784, blue: 0.980)
    }

    /// Warm coral for daily high temperature (#FF6961 on dark).
    static var tempHighTint: Color {
        isLight
            ? Color(red: 0.84, green: 0.24, blue: 0.20)
            : Color(red: 1.0, green: 0.412, blue: 0.380)
    }

    /// Vibrant emerald green for dot-matrix calendar (#22C55E on dark).
    static var calendarEmerald: Color {
        isLight
            ? Color(red: 0.09, green: 0.64, blue: 0.29)
            : Color(red: 0.133, green: 0.773, blue: 0.369)
    }

    /// Center pip inside today's dot-matrix square.
    static var todayCenterDot: Color {
        isLight ? Color.white : Color(red: 0.06, green: 0.07, blue: 0.08)
    }

    /// Live status & module indicator accents.
    static var aiCyan: Color {
        isLight
            ? Color(red: 0.05, green: 0.52, blue: 0.78)
            : Color(red: 0.35, green: 0.84, blue: 1.0)
    }

    static var musicCrimson: Color {
        isLight
            ? Color(red: 0.86, green: 0.18, blue: 0.24)
            : Color(red: 1.0, green: 0.27, blue: 0.33)
    }

    static var focusCoral: Color {
        isLight
            ? Color(red: 0.86, green: 0.34, blue: 0.14)
            : Color(red: 1.0, green: 0.46, blue: 0.26)
    }

    static var shelfViolet: Color {
        isLight
            ? Color(red: 0.48, green: 0.28, blue: 0.82)
            : Color(red: 0.68, green: 0.48, blue: 1.0)
    }
}

// MARK: - Top Chrome Bar (28pt tall, 720pt wide)

/// Ultra-clean 28pt tall Nook X top chrome row spanning the 720pt panoramic island.
struct IslandWidgetTabBar: View {
    @ObservedObject var model: IslandModel
    @Binding var selection: ExpandedPanelTab

    var body: some View {
        IslandWidgetTabBarContent(
            model: model,
            music: model.musicController,
            weather: model.weatherController,
            calendar: model.calendarController,
            todo: model.todoStore,
            focusTools: model.focusToolsController,
            fileShelf: model.fileShelfStore,
            selection: $selection
        )
        .background(Color.clear.preference(key: ExpandedContentIdealWidth.self, value: model.isMenuBar ? 620 : 720))
    }
}

private struct IslandWidgetTabBarContent: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var music: MusicPlaybackController
    @ObservedObject var weather: WeatherController
    @ObservedObject var calendar: CalendarClockController
    @ObservedObject var todo: TodoStore
    @ObservedObject var focusTools: FocusToolsController
    @ObservedObject var fileShelf: FileShelfStore
    @Binding var selection: ExpandedPanelTab

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var visibleTabs: [ExpandedPanelTab] {
        var tabs: [ExpandedPanelTab] = [.overview, .ai]
        if music.isEnabled { tabs.append(.music) }
        if weather.isEnabled { tabs.append(.weather) }
        if calendar.isEnabled { tabs.append(.calendar) }
        if todo.isEnabled { tabs.append(.todo) }
        if focusTools.isEnabled { tabs.append(.focus) }
        if fileShelf.isEnabled { tabs.append(.shelf) }
        return tabs
    }

    private var iconTabs: [ExpandedPanelTab] {
        visibleTabs.filter { $0 != .overview }
    }

    var body: some View {
        let tabs = visibleTabs
        HStack(spacing: 6) {
            // Left: Brand Home pill + minimalist 26×26 icon buttons
            HStack(spacing: 3) {
                BrandHomePill(selected: selection == .overview) {
                    select(.overview)
                }

                Rectangle()
                    .fill(PacerPalette.hairline)
                    .frame(width: 1, height: 12)
                    .padding(.horizontal, 3)
                    .accessibilityHidden(true)

                ForEach(iconTabs) { tab in
                    if tab == .focus && focusTools.isRunning {
                        LivePomodoroChromePill(
                            remaining: focusTools.formattedRemaining,
                            isBreak: focusTools.selectedPreset.isBreak,
                            selected: selection == .focus
                        ) {
                            select(.focus)
                        }
                    } else {
                        ChromeIconTabButton(
                            tab: tab,
                            selected: selection == tab,
                            aiRunningCount: model.running.count,
                            musicPlaying: music.isActivelyPlaying,
                            todoOpenCount: todo.openCount,
                            shelfCount: fileShelf.items.count
                        ) {
                            select(tab)
                        }
                    }
                }
            }

            Spacer(minLength: 10)

            // Right: Frosted date pill + Pin + Settings + Refresh
            HStack(spacing: 4) {
                FrostedDatePill(
                    text: formattedDatePill,
                    selected: selection == .calendar,
                    interactive: calendar.isEnabled
                ) {
                    if calendar.isEnabled {
                        select(.calendar)
                    }
                }

                Rectangle()
                    .fill(PacerPalette.hairline)
                    .frame(width: 1, height: 12)
                    .padding(.horizontal, 2)
                    .accessibilityHidden(true)

                ChromeUtilityButton(
                    symbol: model.pinned ? "pin.fill" : "pin",
                    help: L10n.text(model.pinned ? "common.unpin" : "common.pin"),
                    active: model.pinned
                ) {
                    model.togglePin()
                }

                ChromeUtilityButton(
                    symbol: "gearshape",
                    help: L10n.text("common.settings")
                ) {
                    model.onSettings?(nil)
                }

                ChromeUtilityButton(
                    symbol: "arrow.clockwise",
                    help: L10n.text("common.refresh")
                ) {
                    model.refreshQuota()
                    model.refreshTaskSources()
                }
            }
        }
        .frame(height: 28)
        .padding(.horizontal, IslandMetrics.rowInset)
        .onChange(of: tabs) { _, updated in
            if !updated.contains(selection) {
                selection = .overview
            }
        }
    }

    private var formattedDatePill: String {
        if NookXPalette.isZH {
            return "\(calendar.dateString) \(calendar.weekdayString)"
        }
        return "\(calendar.dateString) · \(calendar.shortWeekdayString)"
    }

    private func select(_ tab: ExpandedPanelTab) {
        if reduceMotion {
            selection = tab
        } else {
            withAnimation(.spring(response: 0.26, dampingFraction: 0.86)) {
                selection = tab
            }
        }
    }
}

private struct BrandHomePill: View {
    let selected: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        let isLight = PacerPalette.light
        Button(action: action) {
            Text("OrbitIsland·环屿")
                .font(.system(size: 11.5, weight: .bold, design: .rounded))
                .tracking(-0.15)
                .lineLimit(1)
                .fixedSize(horizontal: true, vertical: false)
                .foregroundStyle(selected || hovered ? PacerPalette.primary : PacerPalette.secondary)
                .padding(.horizontal, 10)
                .frame(height: 24)
                .background {
                    if selected {
                        Capsule(style: .continuous)
                            .fill(isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.16))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(PacerPalette.overlay(isLight ? 0.08 : 0.14), lineWidth: 0.75)
                            )
                    } else if hovered {
                        Capsule(style: .continuous)
                            .fill(PacerPalette.overlay(0.08))
                    }
                }
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(NookXPalette.isZH ? "主页" : "Home")
        .accessibilityLabel("OrbitIsland·环屿")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ChromeIconTabButton: View {
    let tab: ExpandedPanelTab
    let selected: Bool
    let aiRunningCount: Int
    let musicPlaying: Bool
    let todoOpenCount: Int
    let shelfCount: Int
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let isLight = PacerPalette.light
        Button(action: action) {
            ZStack(alignment: .topTrailing) {
                Image(systemName: tab.symbol(selected: selected))
                    .font(.system(size: 11.5, weight: selected ? .semibold : .medium))
                    .foregroundStyle(iconTint)
                    .frame(width: 26, height: 26)
                    .background {
                        if selected {
                            Circle()
                                .fill(isLight ? Color.black.opacity(0.09) : Color.white.opacity(0.16))
                                .overlay(
                                    Circle()
                                        .strokeBorder(PacerPalette.overlay(isLight ? 0.08 : 0.14), lineWidth: 0.75)
                                )
                        } else if hovered {
                            Circle()
                                .fill(PacerPalette.overlay(0.08))
                        }
                    }

                badgeOverlay
            }
            .frame(width: 26, height: 26)
            .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(tooltipText)
        .accessibilityLabel(tab.title)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private var iconTint: Color {
        if selected { return PacerPalette.primary }
        if hovered { return PacerPalette.primary }
        if tab == .music && musicPlaying { return NookXPalette.musicCrimson }
        if tab == .ai && aiRunningCount > 0 { return NookXPalette.aiCyan }
        return PacerPalette.secondary
    }

    @ViewBuilder
    private var badgeOverlay: some View {
        switch tab {
        case .ai:
            if aiRunningCount > 0 {
                Circle()
                    .fill(NookXPalette.aiCyan)
                    .frame(width: 4.5, height: 4.5)
                    .shadow(color: NookXPalette.aiCyan.opacity(0.65), radius: 2.5)
                    .offset(x: -2.5, y: 3)
            }
        case .music:
            if musicPlaying {
                PulsingStatusDot(tint: NookXPalette.musicCrimson, diameter: 4.5)
                    .offset(x: -1.5, y: 2)
            }
        case .todo:
            if todoOpenCount > 0 {
                Text(todoOpenCount > 9 ? "9+" : "\(todoOpenCount)")
                    .font(.system(size: 7.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(NookXPalette.calendarEmerald)
                    .offset(x: 0.5, y: 1)
            }
        case .shelf:
            if shelfCount > 0 {
                Circle()
                    .fill(NookXPalette.shelfViolet)
                    .frame(width: 4.5, height: 4.5)
                    .offset(x: -2.5, y: 3)
            }
        default:
            EmptyView()
        }
    }

    private var tooltipText: String {
        switch tab {
        case .ai where aiRunningCount > 0:
            return NookXPalette.isZH ? "\(tab.title) · \(aiRunningCount) 运行中" : "\(tab.title) · \(aiRunningCount) active"
        case .todo where todoOpenCount > 0:
            return NookXPalette.isZH ? "\(tab.title) · \(todoOpenCount) 待办" : "\(tab.title) · \(todoOpenCount) open"
        case .shelf where shelfCount > 0:
            return NookXPalette.isZH ? "\(tab.title) · \(shelfCount) 项" : "\(tab.title) · \(shelfCount) items"
        default:
            return tab.title
        }
    }
}

private struct LivePomodoroChromePill: View {
    let remaining: String
    let isBreak: Bool
    let selected: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let tint = isBreak ? NookXPalette.calendarEmerald : NookXPalette.focusCoral
        Button(action: action) {
            HStack(spacing: 4) {
                Image(systemName: isBreak ? "cup.and.saucer.fill" : "timer")
                    .font(.system(size: 9.5, weight: .bold))
                Text(remaining)
                    .font(.system(size: 10.5, weight: .bold, design: .rounded))
                    .monospacedDigit()
            }
            .foregroundStyle(tint)
            .padding(.horizontal, 7.5)
            .frame(height: 22)
            .background(
                Capsule(style: .continuous)
                    .fill(tint.opacity(selected || hovered ? 0.24 : 0.16))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(tint.opacity(selected ? 0.55 : 0.34), lineWidth: 0.75)
            )
            .shadow(color: tint.opacity(PacerPalette.light ? 0.15 : 0.42), radius: 4)
            .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(ExpandedPanelTab.focus.title)
        .accessibilityLabel("\(ExpandedPanelTab.focus.title) \(remaining)")
    }
}

private struct FrostedDatePill: View {
    let text: String
    let selected: Bool
    let interactive: Bool
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let isLight = PacerPalette.light
        Button(action: action) {
            Text(text)
                .font(.system(size: 11, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(selected || hovered ? PacerPalette.primary : PacerPalette.secondary)
                .lineLimit(1)
                .padding(.horizontal, 9)
                .frame(height: 22)
                .background(
                    Capsule(style: .continuous)
                        .fill(
                            selected
                                ? PacerPalette.overlay(isLight ? 0.10 : 0.16)
                                : PacerPalette.overlay(hovered && interactive ? 0.10 : 0.06)
                        )
                )
                .overlay(
                    Capsule(style: .continuous)
                        .strokeBorder(PacerPalette.overlay(isLight ? 0.08 : 0.10), lineWidth: 0.6)
                )
                .contentShape(Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!interactive)
        .onHover { hovered = $0 }
        .help(ExpandedPanelTab.calendar.title)
    }
}

private struct ChromeUtilityButton: View {
    let symbol: String
    let help: String
    var active: Bool = false
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: active ? .semibold : .medium))
                .foregroundStyle(active || hovered ? PacerPalette.primary : PacerPalette.secondary)
                .frame(width: 24, height: 24)
                .background(
                    Circle()
                        .fill(active || hovered ? PacerPalette.overlay(active ? 0.14 : 0.09) : .clear)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct PulsingStatusDot: View {
    let tint: Color
    var diameter: CGFloat = 5
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var pulsing = false

    var body: some View {
        ZStack {
            if !reduceMotion {
                Circle()
                    .fill(tint.opacity(pulsing ? 0.12 : 0.45))
                    .frame(width: pulsing ? diameter * 1.9 : diameter, height: pulsing ? diameter * 1.9 : diameter)
            }
            Circle()
                .fill(tint)
                .frame(width: diameter, height: diameter)
        }
        .frame(width: diameter * 2, height: diameter * 2)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
    }
}

// MARK: - Nook X Panoramic 4-Zone Home Stage (124pt tall × 720pt wide)

/// Borderless panoramic 4-zone Dynamic Island Home stage inspired by Nook X:
/// Zone 1: Compact Dual-Tone Clock + Weather (104pt)
/// Zone 2: Emerald Dot-Matrix Month Calendar (90pt)
/// Zone 3: Live AI Tasks + Multi-Provider Quota & Balance Strip (~306pt)
/// Zone 4: Compact Music & Live Lyrics Player (172pt)
struct NookXHomeStage: View {
    @ObservedObject var model: IslandModel
    let selectTab: (ExpandedPanelTab) -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 4) {
            // Zone 1 (104pt): Compact Dual-Tone Clock + Weather
            HomeClockWeatherZone(
                calendar: model.calendarController,
                weather: model.weatherController,
                selectTab: selectTab
            )
            .frame(width: 104, height: 120, alignment: .leading)

            PanoramicZoneDivider()

            // Zone 2 (90pt): Compact Green Dot-Matrix Month Calendar
            HomeDotMatrixCalendarZone(
                calendar: model.calendarController,
                openCalendar: { selectTab(.calendar) }
            )
            .frame(width: 90, height: 120)

            PanoramicZoneDivider()

            // Zone 3 (~306pt): Hero Codex Pacer Live AI Tasks + Multi-Provider Quota Strip
            HomeCodexPacerZone(
                model: model,
                selectTab: selectTab
            )
            .frame(minWidth: 230, maxWidth: .infinity, minHeight: 120, maxHeight: 120)

            PanoramicZoneDivider()

            // Zone 4 (172pt): Compact Music & Live Lyrics Player
            HomeMusicPlayerZone(
                music: model.musicController,
                openMusic: { selectTab(.music) }
            )
            .frame(width: 172, height: 120)
        }
        .frame(height: 124)
        .padding(.horizontal, IslandMetrics.rowInset)
    }
}

/// Lightweight wrapper kept for compatibility with any caller referencing `OverviewWidgetsDeck`.
struct OverviewWidgetsDeck: View {
    @ObservedObject var model: IslandModel
    let selectTab: (ExpandedPanelTab) -> Void

    var body: some View {
        NookXHomeStage(model: model, selectTab: selectTab)
    }
}

/// Feather-light faded vertical hairline separating panoramic zones without boxing them.
private struct PanoramicZoneDivider: View {
    var body: some View {
        LinearGradient(
            colors: [
                .clear,
                PacerPalette.overlay(PacerPalette.light ? 0.11 : 0.09),
                PacerPalette.overlay(PacerPalette.light ? 0.11 : 0.09),
                .clear
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 1, height: 86)
        .accessibilityHidden(true)
    }
}

// MARK: - Zone 1: Compact Dual-Tone Clock + Weather (104pt)

private struct HomeClockWeatherZone: View {
    @ObservedObject var calendar: CalendarClockController
    @ObservedObject var weather: WeatherController
    let selectTab: (ExpandedPanelTab) -> Void

    @State private var hovered = false

    var body: some View {
        Button {
            selectTab(weather.isEnabled ? .weather : .calendar)
        } label: {
            VStack(alignment: .leading, spacing: 5) {
                // Top: Tiny weather SF symbol + condition
                weatherTopLine

                // Middle: Dual-tone bold rounded monospaced clock (HH primary + :mm warm amber + optional AM/PM)
                HStack(alignment: .firstTextBaseline, spacing: 3.5) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(calendar.hourString)
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.primary)
                        Text(":\(calendar.minuteString)")
                            .font(.system(size: 26, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(NookXPalette.clockAmber)
                    }
                    .tracking(-0.5)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                    if !calendar.uses24HourClock, let amPm = calendar.amPmString, !amPm.isEmpty {
                        Text(amPm)
                            .font(.system(size: 8.5, weight: .bold, design: .rounded))
                            .foregroundStyle(PacerPalette.secondary)
                            .padding(.horizontal, 3.5)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(PacerPalette.overlay(PacerPalette.light ? 0.08 : 0.12))
                            )
                            .fixedSize()
                    }
                }
                .scaleEffect(hovered ? 1.02 : 1.0, anchor: .leading)
                .animation(.easeOut(duration: 0.14), value: hovered)

                // Bottom: Low/High temperatures or lunar date fallback
                bottomMetricsLine
            }
            .padding(.leading, 2)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            .opacity(hovered ? 1.0 : 0.94)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(weatherTooltip)
    }

    @ViewBuilder
    private var weatherTopLine: some View {
        if weather.isEnabled, let snap = weather.snapshot {
            HStack(spacing: 4) {
                Image(systemName: WMOWeather.symbol(for: snap.weatherCode, isDay: snap.isDay))
                    .symbolRenderingMode(.multicolor)
                    .font(.system(size: 11, weight: .semibold))
                    .shadow(
                        color: WMOWeather.tint(for: snap.weatherCode, isDay: snap.isDay, lightSurface: PacerPalette.light)
                            .opacity(PacerPalette.light ? 0.18 : 0.45),
                        radius: 4
                    )

                Text(WMOWeather.description(for: snap.weatherCode))
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(NookXPalette.weatherConditionTint)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        } else {
            HStack(spacing: 4) {
                Image(systemName: weather.isEnabled ? "cloud.sun.fill" : "calendar")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(NookXPalette.weatherConditionTint)

                Text(weather.isEnabled
                     ? (NookXPalette.isZH ? "获取天气中…" : "Weather…")
                     : calendar.shortWeekdayString)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)
            }
        }
    }

    @ViewBuilder
    private var bottomMetricsLine: some View {
        if weather.isEnabled, let snap = weather.snapshot {
            HStack(spacing: 7) {
                HStack(spacing: 2) {
                    Text("▾")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(NookXPalette.tempLowTint)
                    Text(weather.unit.formatted(snap.lowC))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(NookXPalette.tempLowTint)
                }

                HStack(spacing: 2) {
                    Text("▴")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(NookXPalette.tempHighTint)
                    Text(weather.unit.formatted(snap.highC))
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(NookXPalette.tempHighTint)
                }
            }
            .lineLimit(1)
        } else if calendar.showsLunarDate, let lunar = calendar.lunarDateString {
            HStack(spacing: 3.5) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 9, weight: .medium))
                    .foregroundStyle(NookXPalette.clockAmber)
                Text(lunar)
                    .font(.system(size: 10.5, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)
            }
        } else {
            Text(calendar.dateString)
                .font(.system(size: 10.5, weight: .medium))
                .foregroundStyle(PacerPalette.secondary)
                .lineLimit(1)
        }
    }

    private var weatherTooltip: String {
        guard weather.isEnabled, let snap = weather.snapshot else {
            return "\(calendar.dateString) \(calendar.weekdayString)"
        }
        return "\(snap.cityName) · \(weather.unit.formatted(snap.temperatureC, includeUnit: true)) · \(WMOWeather.description(for: snap.weatherCode))"
    }
}

// MARK: - Zone 2: Compact Green Dot-Matrix Month Calendar (90pt)

private struct HomeDotMatrixCalendarZone: View {
    @ObservedObject var calendar: CalendarClockController
    let openCalendar: () -> Void

    @State private var hovered = false

    private static let sundayFirstLetters = ["S", "M", "T", "W", "T", "F", "S"]
    private static let mondayFirstLetters = ["M", "T", "W", "T", "F", "S", "S"]
    private static let squareSize: CGFloat = 8
    private static let gridSpacing: CGFloat = 2.8

    var body: some View {
        let weekStartsOnMonday = calendar.weekStartsOnMonday
        let weekdayLetters = weekStartsOnMonday ? Self.mondayFirstLetters : Self.sundayFirstLetters
        let matrix = buildCurrentMonthMatrix(for: calendar.now, weekStartsOnMonday: weekStartsOnMonday)
        let columns = Array(repeating: GridItem(.fixed(Self.squareSize), spacing: Self.gridSpacing), count: 7)

        Button(action: openCalendar) {
            VStack(spacing: 4) {
                // Micro weekday header: M T W T F S S or S M T W T F S (today highlighted in amber-orange)
                LazyVGrid(columns: columns, spacing: 0) {
                    ForEach(0..<7, id: \.self) { index in
                        let isTodayWeekday = index == matrix.todayWeekdayIndex
                        Text(weekdayLetters[index])
                            .font(.system(size: 8.5, weight: isTodayWeekday ? .bold : .semibold, design: .rounded))
                            .foregroundStyle(isTodayWeekday ? NookXPalette.clockAmber : PacerPalette.tertiary)
                            .frame(width: Self.squareSize, height: 10)
                    }
                }

                // 7-column rounded-square dot matrix (8×8pt, cornerRadius 2.2, spacing 2.8pt)
                LazyVGrid(columns: columns, spacing: Self.gridSpacing) {
                    ForEach(matrix.slots) { slot in
                        dotView(for: slot)
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .scaleEffect(hovered ? 1.03 : 1.0)
            .animation(.easeOut(duration: 0.14), value: hovered)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help("\(calendar.dateString) \(calendar.weekdayString)")
        .accessibilityLabel(ExpandedPanelTab.calendar.title)
    }

    @ViewBuilder
    private func dotView(for slot: MonthDotSlot) -> some View {
        let shape = RoundedRectangle(cornerRadius: 2.2, style: .continuous)
        switch slot.state {
        case .empty:
            Color.clear
                .frame(width: Self.squareSize, height: Self.squareSize)
        case .past:
            shape
                .fill(NookXPalette.calendarEmerald)
                .frame(width: Self.squareSize, height: Self.squareSize)
        case .today:
            ZStack {
                shape
                    .fill(NookXPalette.calendarEmerald)
                    .shadow(
                        color: NookXPalette.calendarEmerald.opacity(PacerPalette.light ? 0.35 : 0.72),
                        radius: 3
                    )
                Circle()
                    .fill(NookXPalette.todayCenterDot)
                    .frame(width: 3, height: 3)
            }
            .frame(width: Self.squareSize, height: Self.squareSize)
        case .future:
            shape
                .fill(PacerPalette.overlay(PacerPalette.light ? 0.14 : 0.18))
                .frame(width: Self.squareSize, height: Self.squareSize)
        }
    }

    private func buildCurrentMonthMatrix(for date: Date, weekStartsOnMonday: Bool) -> MonthDotMatrix {
        let cal = Calendar.current
        let comps = cal.dateComponents([.year, .month, .day, .weekday], from: date)
        let todayDay = comps.day ?? 1
        let firstWeekdayOffset = weekStartsOnMonday ? 2 : 1 // 1 = Sun, 2 = Mon
        let todayWeekdayIndex = ((comps.weekday ?? firstWeekdayOffset) - firstWeekdayOffset + 7) % 7

        let firstOfMonth = cal.date(from: DateComponents(year: comps.year, month: comps.month, day: 1)) ?? date
        let firstWeekday = cal.component(.weekday, from: firstOfMonth) // 1 = Sun ... 7 = Sat
        let leadingEmpty = (firstWeekday - firstWeekdayOffset + 7) % 7
        let daysInMonth = cal.range(of: .day, in: .month, for: firstOfMonth)?.count ?? 30

        let rawCount = leadingEmpty + daysInMonth
        let totalRows = rawCount > 35 ? 6 : 5
        let totalSlots = totalRows * 7

        var slots: [MonthDotSlot] = []
        slots.reserveCapacity(totalSlots)
        for index in 0..<totalSlots {
            let day = index - leadingEmpty + 1
            let state: MonthDotSlot.State
            if day < 1 || day > daysInMonth {
                state = .empty
            } else if day < todayDay {
                state = .past
            } else if day == todayDay {
                state = .today
            } else {
                state = .future
            }
            slots.append(MonthDotSlot(id: index, state: state))
        }
        return MonthDotMatrix(todayWeekdayIndex: todayWeekdayIndex, slots: slots)
    }
}

private struct MonthDotSlot: Identifiable {
    enum State { case empty, past, today, future }
    let id: Int
    let state: State
}

private struct MonthDotMatrix {
    let todayWeekdayIndex: Int
    let slots: [MonthDotSlot]
}

// MARK: - Zone 3: Hero Codex Pacer Live AI Tasks + Multi-Provider Quota Strip (~306pt)

private struct HomeCodexPacerZone: View {
    @ObservedObject var model: IslandModel
    let selectTab: (ExpandedPanelTab) -> Void

    @State private var headerHovered = false
    @State private var detailsHovered = false
    @State private var quotaHovered = false

    private var rows: [ActivityTaskRowPresentation] {
        Array(model.taskPresentation.rows.prefix(2))
    }

    private var shownProviders: [AgentProvider] {
        Array(model.enabledProviders.prefix(4))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            // Top half: Live AI Tasks header + up to 2 borderless interactive task rows
            tasksHeaderRow

            if rows.isEmpty {
                idleTaskRow
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(rows, id: \.activity.id) { row in
                        HomeCompactTaskRow(
                            row: row,
                            canOpen: model.canOpen(row.activity)
                        ) {
                            if model.canOpen(row.activity) {
                                model.open(row.activity)
                            } else {
                                selectTab(.ai)
                            }
                        }
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }

            // Subtle horizontal hairline
            Rectangle()
                .fill(PacerPalette.hairline)
                .frame(height: 1)

            // Bottom half: Multi-Provider Quota & Balance Strip
            providerQuotaStrip
        }
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private var tasksHeaderRow: some View {
        let runningCount = model.running.count
        let isRunning = runningCount > 0

        return HStack(spacing: 6) {
            Button {
                selectTab(.ai)
            } label: {
                HStack(spacing: 5) {
                    Text(NookXPalette.isZH ? "任务" : "Tasks")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(headerHovered ? PacerPalette.primary : PacerPalette.secondary)
                        .lineLimit(1)

                    HStack(spacing: 3.5) {
                        if isRunning {
                            PulsingStatusDot(tint: NookXPalette.aiCyan, diameter: 4)
                        } else {
                            Circle()
                                .fill(PacerPalette.overlay(0.30))
                                .frame(width: 4.5, height: 4.5)
                        }

                        Text(
                            isRunning
                                ? (NookXPalette.isZH ? "\(runningCount) 运行中" : "\(runningCount) active")
                                : (NookXPalette.isZH ? "空闲" : "Idle")
                        )
                        .font(.system(size: 9.5, weight: isRunning ? .semibold : .medium, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(isRunning ? NookXPalette.aiCyan : PacerPalette.tertiary)
                        .lineLimit(1)
                    }
                    .padding(.horizontal, 5.5)
                    .frame(height: 15)
                    .background(
                        Capsule(style: .continuous)
                            .fill(isRunning ? NookXPalette.aiCyan.opacity(0.14) : PacerPalette.overlay(0.07))
                    )

                    if let rateText = model.headerRateText {
                        HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                            Text(rateText)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(model.rateIsFresh ? PacerPalette.primary : PacerPalette.secondary)
                            Text("t/s")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(PacerPalette.tertiary)
                        }
                        .monospacedDigit()
                        .lineLimit(1)
                    }
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { headerHovered = $0 }
            .help(ExpandedPanelTab.ai.title)

            Spacer(minLength: 4)

            Button {
                selectTab(.ai)
            } label: {
                Text(NookXPalette.isZH ? "详情 ›" : "Details ›")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(detailsHovered ? PacerPalette.primary : PacerPalette.tertiary)
                    .padding(.horizontal, 4)
                    .frame(height: 16)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .onHover { detailsHovered = $0 }
            .help(ExpandedPanelTab.ai.title)
        }
        .frame(height: 16)
    }

    private var idleTaskRow: some View {
        HStack(spacing: 7) {
            StatusGlyph(symbol: StatusSymbols.idle, tint: PacerPalette.secondary)
            Text(L10n.text("activity.no_tasks"))
                .font(.system(size: 11.5, weight: .medium))
                .foregroundStyle(PacerPalette.secondary)
                .lineLimit(1)
                .truncationMode(.tail)

            Spacer(minLength: 4)

            if !model.appButtonProviders.isEmpty {
                HStack(spacing: 4) {
                    ForEach(model.appButtonProviders, id: \.self) { provider in
                        HomeQuickAppButton(provider: provider) {
                            model.openDesktopApplication(provider)
                        }
                    }
                }
            }
        }
        .padding(.horizontal, 2)
    }

    private var providerQuotaStrip: some View {
        Button {
            selectTab(.ai)
        } label: {
            Group {
                if shownProviders.isEmpty {
                    Text(L10n.text("provider.none_enabled"))
                        .font(.system(size: 10.5, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    HStack(spacing: 8) {
                        ForEach(shownProviders, id: \.self) { provider in
                            HomeProviderQuotaItem(model: model, provider: provider)
                            if provider != shownProviders.last {
                                Spacer(minLength: 0)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .frame(height: 28)
            .opacity(quotaHovered ? 1.0 : 0.94)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { quotaHovered = $0 }
        .help(ExpandedPanelTab.ai.title)
    }
}

private struct HomeCompactTaskRow: View {
    let row: ActivityTaskRowPresentation
    let canOpen: Bool
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovered = false

    private var rateColor: Color {
        row.rate?.isFresh == true && !row.dimmed ? PacerPalette.primary : PacerPalette.secondary
    }

    private var modelColor: Color {
        row.activity.provider.shade(light: PacerPalette.light).opacity(row.dimmed ? 0.65 : 0.90)
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 7) {
                let full = TaskStatusIconNSView.diameter
                let side: CGFloat = 22
                TaskStatusIconView(
                    id: row.activity.id,
                    ring: row.progressRing,
                    face: TaskRowView.face(row),
                    contextFraction: row.contextLevel?.fraction,
                    compactingSince: row.compactingSince,
                    color: TaskRowView.color(row),
                    animates: !reduceMotion,
                    completionPulseOnly: row.activity.provider == .codex
                )
                .frame(width: full, height: full)
                .scaleEffect(side / full)
                .frame(width: side, height: side)
                .accessibilityHidden(true)

                VStack(alignment: .leading, spacing: 0.5) {
                    HStack(spacing: 5) {
                        Text(row.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(row.dimmed ? PacerPalette.secondary : PacerPalette.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Spacer(minLength: 4)

                        if let rateText = row.rateText {
                            HStack(alignment: .firstTextBaseline, spacing: 1) {
                                Text(rateText)
                                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                                    .foregroundStyle(rateColor)
                                Text("t/s")
                                    .font(.system(size: 8.5, weight: .medium))
                                    .foregroundStyle(PacerPalette.tertiary)
                            }
                            .monospacedDigit()
                            .fixedSize()
                        } else if let progress = row.progressRing {
                            Text("\(Int((min(1, max(0, progress.fraction)) * 100).rounded()))%")
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(TaskRowView.color(row))
                                .fixedSize()
                        }
                    }

                    HStack(spacing: 4) {
                        Text(row.status)
                            .foregroundStyle(TaskRowView.detailColor(row))
                            .lineLimit(1)
                            .truncationMode(.tail)

                        Text("·")
                            .foregroundStyle(PacerPalette.tertiary)

                        Text(row.model)
                            .foregroundStyle(modelColor)
                            .lineLimit(1)
                            .truncationMode(.tail)
                            .layoutPriority(-1)
                    }
                    .font(.system(size: 10, weight: .medium))
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 1.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(hovered ? PacerPalette.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(canOpen ? row.title : ExpandedPanelTab.ai.title)
    }
}

private struct HomeQuickAppButton: View {
    let provider: AgentProvider
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            ProviderAppIcon(provider: provider, size: 14)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(hovered ? PacerPalette.hover : PacerPalette.overlay(0.06))
                )
                .scaleEffect(hovered ? 1.06 : 1.0)
                .animation(.easeOut(duration: 0.12), value: hovered)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(L10n.text("activity.open_app", provider.displayName))
        .accessibilityLabel(L10n.text("activity.open_app", provider.displayName))
    }
}

private struct HomeProviderQuotaItem: View {
    @ObservedObject var model: IslandModel
    let provider: AgentProvider

    private var descriptor: HarnessDescriptor? {
        HarnessRegistry.descriptor(for: provider)
    }

    var body: some View {
        let info = readingInfo
        HStack(spacing: 5) {
            HomeMiniQuotaRing(
                outerFraction: info.outerFraction,
                innerFraction: info.innerFraction,
                tint: info.ringTint,
                stale: info.stale
            )

            VStack(alignment: .leading, spacing: 0.5) {
                Text(provider.displayName)
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(provider.tint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

                Text(info.valueText)
                    .font(.system(size: 10, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(info.valueTint)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                    .allowsTightening(true)
            }
        }
        .opacity(info.stale ? 0.65 : 1)
    }

    private struct ReadingInfo {
        let outerFraction: Double?
        let innerFraction: Double?
        let ringTint: Color
        let valueText: String
        let valueTint: Color
        let stale: Bool
    }

    private var readingInfo: ReadingInfo {
        if descriptor?.hasQuotaWindows == true {
            let fiveHour = QuotaRingReading(quota: model.dashboardQuota(provider: provider, period: .fiveHour), now: model.now)
            let weekly = QuotaRingReading(quota: model.dashboardQuota(provider: provider, period: .weekly), now: model.now)
            let outer = fiveHour.fraction ?? weekly.fraction
            let inner = (fiveHour.fraction != nil && weekly.fraction != nil) ? weekly.fraction : nil
            let stale = fiveHour.stale || weekly.stale || model.providerQuotaError(provider) != nil
            let text: String
            if let h5 = fiveHour.fraction, let w7 = weekly.fraction {
                text = "5h \(Int((h5 * 100).rounded()))% · 7d \(Int((w7 * 100).rounded()))%"
            } else if let h5 = fiveHour.fraction {
                text = "\(Int((h5 * 100).rounded()))%"
            } else if let w7 = weekly.fraction {
                text = "\(Int((w7 * 100).rounded()))%"
            } else {
                text = "—"
            }
            return ReadingInfo(
                outerFraction: outer,
                innerFraction: inner,
                ringTint: provider.tint,
                valueText: text,
                valueTint: outer == nil ? PacerPalette.tertiary : PacerPalette.primary,
                stale: stale
            )
        }

        if provider == .deepseek {
            let wallet = model.deepseekWallet
            let outer: Double?
            if let budget = wallet.ringBudget(prefer: model.deepseekRingPeriod) {
                outer = max(0, min(1, 1.0 - budget.usedFraction))
            } else if let balance = wallet.balance {
                if balance.isExhausted || wallet.state == .exhausted {
                    outer = 0
                } else {
                    outer = min(1, max(0.08, balance.total / max(wallet.lowLine * 5, 50)))
                }
            } else {
                outer = nil
            }
            let ringTint: Color = wallet.state == .exhausted
                ? PacerPalette.danger
                : wallet.state == .low ? PacerPalette.attention : provider.tint
            let text: String
            if let balance = wallet.balance {
                text = DeepSeekWallet.compactAmount(balance.total)
            } else if model.deepseekRefreshing {
                text = "…"
            } else {
                text = "—"
            }
            let valueTint: Color = wallet.state == .exhausted
                ? PacerPalette.danger
                : wallet.state == .low ? PacerPalette.attention
                : wallet.balance == nil ? PacerPalette.tertiary : PacerPalette.primary
            return ReadingInfo(
                outerFraction: outer,
                innerFraction: nil,
                ringTint: ringTint,
                valueText: text,
                valueTint: valueTint,
                stale: wallet.state == .stale
            )
        }

        if descriptor?.reportsAccountCredits == true {
            let reading = model.harnessCredits[provider]?.reading(at: model.now)
            let outer = reading?.monthlyFraction ?? reading?.fraction
            let stale = model.harnessAccount(provider)?.state == .unavailable
            let text: String
            if let reading {
                let amount = HarnessAccountCredits.compactAmount(reading.remaining)
                if let pct = reading.percent {
                    text = "\(amount) · \(Int(pct.rounded()))%"
                } else {
                    text = amount
                }
            } else {
                text = "—"
            }
            return ReadingInfo(
                outerFraction: outer,
                innerFraction: nil,
                ringTint: provider.tint,
                valueText: text,
                valueTint: reading == nil ? PacerPalette.tertiary : PacerPalette.primary,
                stale: stale
            )
        }

        return ReadingInfo(
            outerFraction: nil,
            innerFraction: nil,
            ringTint: provider.tint,
            valueText: "—",
            valueTint: PacerPalette.tertiary,
            stale: false
        )
    }
}

private struct HomeMiniQuotaRing: View {
    let outerFraction: Double?
    let innerFraction: Double?
    let tint: Color
    let stale: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    PacerPalette.track,
                    style: StrokeStyle(
                        lineWidth: 2.5,
                        lineCap: .round,
                        dash: outerFraction == nil ? [2, 3] : []
                    )
                )

            if let outerFraction, outerFraction > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, max(0, outerFraction))))
                    .stroke(tint, style: StrokeStyle(lineWidth: 2.5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
            }

            if let innerFraction {
                Circle()
                    .stroke(PacerPalette.track.opacity(0.75), lineWidth: 1.6)
                    .padding(4)

                if innerFraction > 0 {
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0, innerFraction))))
                        .stroke(tint.opacity(0.84), style: StrokeStyle(lineWidth: 1.6, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(4)
                }
            }
        }
        .frame(width: 22, height: 22)
        .opacity(stale ? 0.55 : 1)
        .accessibilityHidden(true)
    }
}

// MARK: - Zone 4: Compact Music & Live Synced Lyrics Player (172pt)

private struct HomeMusicPlayerZone: View {
    @ObservedObject var music: MusicPlaybackController
    let openMusic: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var artworkHovered = false
    @State private var titleHovered = false
    @State private var dragFraction: Double?

    private var trackTitle: String {
        if let title = music.track?.title, !title.isEmpty {
            return title
        }
        return NookXPalette.isZH ? "未在播放" : "Not Playing"
    }

    private var liveLyricText: String {
        if let line = music.currentLyricLine?.text.trimmingCharacters(in: .whitespacesAndNewlines), !line.isEmpty {
            return line
        }
        if let fallback = music.track?.fallbackLyric?.trimmingCharacters(in: .whitespacesAndNewlines), !fallback.isEmpty {
            return fallback
        }
        if let subtitle = music.track?.displaySubtitle, !subtitle.isEmpty {
            return subtitle
        }
        return NookXPalette.isZH ? "点击播放音乐" : "Click to play music"
    }

    private var duration: TimeInterval {
        max(0, music.track?.duration ?? 0)
    }

    private var displayedElapsed: TimeInterval {
        if let dragFraction, duration > 0 {
            return dragFraction * duration
        }
        return max(0, min(duration > 0 ? duration : music.currentElapsed, music.currentElapsed))
    }

    private var progressFraction: Double {
        if let dragFraction { return min(1, max(0, dragFraction)) }
        guard duration > 0 else { return 0 }
        return min(1, max(0, music.currentElapsed / duration))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 7) {
            // Top row: 44×44 artwork + title/EQ & live synced lyric
            HStack(alignment: .center, spacing: 8) {
                Button(action: openMusic) {
                    albumArtworkView
                }
                .buttonStyle(.plain)
                .onHover { artworkHovered = $0 }
                .help(ExpandedPanelTab.music.title)

                Button(action: openMusic) {
                    VStack(alignment: .leading, spacing: 2.5) {
                        HStack(spacing: 4) {
                            Text(trackTitle)
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(music.track != nil ? PacerPalette.primary : PacerPalette.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .opacity(titleHovered ? 0.82 : 1.0)

                            Spacer(minLength: 2)

                            if music.isActivelyPlaying {
                                ThreeBarEqualizer(tint: PacerPalette.primary)
                            }
                        }
                        .frame(height: 16)

                        let lyric = liveLyricText
                        ZStack(alignment: .leading) {
                            Text(lyric)
                                .id(lyric)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(PacerPalette.secondary)
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .transition(
                                    reduceMotion
                                        ? .opacity
                                        : .asymmetric(
                                            insertion: .opacity.combined(with: .offset(y: 4)),
                                            removal: .opacity.combined(with: .offset(y: -4))
                                        )
                                )
                        }
                        .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14, alignment: .leading)
                        .clipped()
                        .animation(.easeInOut(duration: 0.26), value: lyric)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { titleHovered = $0 }
                .help(ExpandedPanelTab.music.title)
            }
            .frame(height: 44)

            // Middle row: Slim 3pt interactive progress bar + 0:18 / 3:10 timestamps
            VStack(spacing: 2) {
                interactiveProgressBar

                HStack(spacing: 4) {
                    Text(formatTime(displayedElapsed))
                    Spacer(minLength: 4)
                    Text(duration > 0 ? formatTime(duration) : "--:--")
                }
                .font(.system(size: 9, weight: .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(PacerPalette.tertiary)
            }

            // Bottom row: 3 centered compact circular transport buttons (22pt, 26pt, 22pt)
            HStack(spacing: 14) {
                GlassTransportButton(
                    symbol: "backward.fill",
                    diameter: 22,
                    iconSize: 9,
                    prominent: false,
                    help: NookXPalette.isZH ? "上一首" : "Previous"
                ) {
                    music.previousTrack()
                }

                GlassTransportButton(
                    symbol: music.isActivelyPlaying ? "pause.fill" : "play.fill",
                    diameter: 26,
                    iconSize: 10.5,
                    prominent: true,
                    help: music.isActivelyPlaying
                        ? (NookXPalette.isZH ? "暂停" : "Pause")
                        : (NookXPalette.isZH ? "播放" : "Play")
                ) {
                    music.togglePlayPause()
                }

                GlassTransportButton(
                    symbol: "forward.fill",
                    diameter: 22,
                    iconSize: 9,
                    prominent: false,
                    help: NookXPalette.isZH ? "下一首" : "Next"
                ) {
                    music.nextTrack()
                }
            }
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    private var albumArtworkView: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        return ZStack(alignment: .bottomTrailing) {
            Group {
                if let image = music.artworkImage {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fill)
                } else {
                    ZStack {
                        LinearGradient(
                            colors: PacerPalette.light
                                ? [Color(red: 0.85, green: 0.86, blue: 0.90), Color(red: 0.76, green: 0.78, blue: 0.84)]
                                : [Color(red: 0.22, green: 0.23, blue: 0.28), Color(red: 0.11, green: 0.12, blue: 0.15)],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                        Image(systemName: "music.note")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(PacerPalette.secondary.opacity(0.65))
                    }
                }
            }
            .frame(width: 44, height: 44)
            .clipShape(shape)
            .overlay(
                shape.strokeBorder(PacerPalette.overlay(PacerPalette.light ? 0.12 : 0.14), lineWidth: 0.65)
            )
            .shadow(
                color: Color.black.opacity(PacerPalette.light ? 0.14 : 0.36),
                radius: artworkHovered ? 7 : 5,
                x: 0,
                y: 2.5
            )
            .scaleEffect(artworkHovered ? 1.03 : 1.0)
            .animation(.easeOut(duration: 0.16), value: artworkHovered)

            // Subtle 14×14 bottom-right dark music badge
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(Color.black.opacity(0.68))
                .overlay(
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5)
                )
                .overlay {
                    Image(systemName: "music.note")
                        .font(.system(size: 7.5, weight: .semibold))
                        .foregroundStyle(music.isActivelyPlaying ? NookXPalette.musicCrimson : Color.white.opacity(0.92))
                }
                .frame(width: 14, height: 14)
                .padding(2.5)
        }
        .frame(width: 44, height: 44)
    }

    private var interactiveProgressBar: some View {
        GeometryReader { geo in
            let width = max(1, geo.size.width)
            let fillWidth = max(progressFraction > 0 ? 3 : 0, width * progressFraction)

            ZStack(alignment: .leading) {
                Capsule(style: .continuous)
                    .fill(PacerPalette.overlay(PacerPalette.light ? 0.14 : 0.18))
                    .frame(height: 3)

                Capsule(style: .continuous)
                    .fill(PacerPalette.primary)
                    .frame(width: fillWidth, height: 3)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
            .contentShape(Rectangle())
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        guard duration > 0 else { return }
                        let fraction = min(1, max(0, value.location.x / width))
                        dragFraction = fraction
                    }
                    .onEnded { value in
                        defer { dragFraction = nil }
                        guard duration > 0 else { return }
                        let fraction = min(1, max(0, value.location.x / width))
                        music.seekLocalLyricClock(to: fraction * duration)
                    }
            )
        }
        .frame(height: 8)
    }

    private func formatTime(_ seconds: TimeInterval) -> String {
        guard seconds.isFinite && seconds >= 0 else { return "0:00" }
        let total = Int(seconds.rounded(.down))
        let minutes = total / 60
        let secs = total % 60
        return String(format: "%d:%02d", minutes, secs)
    }
}

private struct GlassTransportButton: View {
    let symbol: String
    let diameter: CGFloat
    let iconSize: CGFloat
    let prominent: Bool
    let help: String
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let isLight = PacerPalette.light
        let baseOpacity = prominent ? (isLight ? 0.13 : 0.20) : (isLight ? 0.08 : 0.14)
        let hoverOpacity = prominent ? (isLight ? 0.20 : 0.30) : (isLight ? 0.15 : 0.22)

        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: iconSize, weight: .semibold))
                .foregroundStyle(PacerPalette.primary)
                .offset(x: symbol == "play.fill" ? 0.8 : 0)
                .frame(width: diameter, height: diameter)
                .background(
                    Circle()
                        .fill(PacerPalette.overlay(hovered ? hoverOpacity : baseOpacity))
                )
                .overlay(
                    Circle()
                        .strokeBorder(PacerPalette.overlay(isLight ? 0.08 : 0.10), lineWidth: 0.5)
                )
                .scaleEffect(hovered ? 1.07 : 1.0)
                .animation(.easeOut(duration: 0.12), value: hovered)
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

private struct ThreeBarEqualizer: View {
    let tint: Color
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        if reduceMotion {
            HStack(alignment: .bottom, spacing: 2) {
                bar(height: 6)
                bar(height: 10)
                bar(height: 7)
            }
            .frame(width: 11, height: 11, alignment: .bottom)
        } else {
            TimelineView(.animation(minimumInterval: 1.0 / 20.0)) { context in
                let t = context.date.timeIntervalSinceReferenceDate
                HStack(alignment: .bottom, spacing: 2) {
                    bar(height: 3.5 + 7.5 * (0.5 + 0.5 * sin(t * 7.2)))
                    bar(height: 3.5 + 7.5 * (0.5 + 0.5 * sin(t * 9.1 + 1.4)))
                    bar(height: 3.5 + 7.5 * (0.5 + 0.5 * sin(t * 6.4 + 2.7)))
                }
                .frame(width: 11, height: 11, alignment: .bottom)
            }
        }
    }

    private func bar(height: CGFloat) -> some View {
        Capsule(style: .continuous)
            .fill(tint)
            .frame(width: 2.2, height: max(3, min(11, height)))
    }
}
