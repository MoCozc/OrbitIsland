import PacerCore
import SwiftUI

struct SettingsWidgetsPane: View {
    @ObservedObject var model: IslandModel
    @ObservedObject var music: MusicPlaybackController
    @ObservedObject var weather: WeatherController
    @ObservedObject var calendar: CalendarClockController
    @ObservedObject var todo: TodoStore
    @ObservedObject var focusTools: FocusToolsController
    @ObservedObject var fileShelf: FileShelfStore

    private var isZH: Bool { L10n.language == .simplifiedChinese }

    @AppStorage("widgetMusicDismissedAXHint") private var dismissedAXHint = false
    @State private var cityQuery = ""
    @State private var searchResults: [WeatherCity] = []
    @State private var isSearchingCities = false
    @State private var searchTask: Task<Void, Never>?

    var body: some View {
        // MARK: Interaction & Gestures
        MainCard(
            title: isZH ? "展开与交互" : "Interaction & Gestures",
            footer: isZH
                ? "展开灵动岛时支持快捷键：⌘1~⌘8 直达模块、← / → 左右切换、Space 播放或暂停音乐；已关闭上游自动更新以保护定制功能。"
                : "Shortcuts while expanded: ⌘1–⌘8 jump to tabs, ← / → step tabs, Space plays/pauses music. Upstream auto-updates are disabled to preserve custom features."
        ) {
            CardToggle(
                title: isZH ? "触控板双指横向滑动切换模块" : "Two-finger swipe to switch tabs",
                detail: isZH ? "展开灵动岛时在面板上双指左右轻扫即可切换页面" : "Swipe horizontally with two fingers on the expanded island to switch tabs",
                isOn: $model.trackpadSwipeEnabled
            )
            if model.trackpadSwipeEnabled {
                CardToggle(
                    title: isZH ? "反转双指滑动方向" : "Reverse swipe direction",
                    isOn: $model.trackpadSwipeReversed
                )
            }
            CardToggle(
                title: isZH ? "记住上次打开的模块" : "Remember last opened tab",
                detail: isZH ? "关闭后再展开时保留上次停留的标签页，而不是每次回到环屿首页" : "Reopen on the last visited tab instead of resetting to Home",
                isOn: $model.rememberLastPanelTab
            )
        }

        // MARK: Music & Lyrics
        MainCard(
            title: L10n.text("widgets.music.section"),
            footer: L10n.text("widgets.music.footer")
        ) {
            CardToggle(
                title: L10n.text("widgets.music.enable"),
                detail: L10n.text("widgets.music.enable_detail"),
                isOn: $music.isEnabled
            )
            if music.isEnabled {
                CardToggle(
                    title: L10n.text("widgets.music.collapsed_lyrics"),
                    detail: L10n.text("widgets.music.collapsed_lyrics_detail"),
                    isOn: $music.showsCollapsedLyrics
                )
                CardPicker(
                    title: L10n.text("widgets.music.filter"),
                    selection: $music.playerFilter,
                    options: MusicPlayerFilter.allCases.map { ($0, $0.label) }
                )
                CardToggle(
                    title: L10n.text("widgets.music.show_translation"),
                    isOn: $music.showsTranslation
                )
                CardToggle(
                    title: isZH ? "黑胶唱片旋转动效" : "Spinning vinyl animation",
                    detail: isZH ? "关闭后音乐详情页仅显示专辑封面，进一步降低静默耗电" : "Show album cover only without rotating vinyl disc",
                    isOn: $music.showsVinylAnimation
                )
                CardRow(
                    title: isZH ? "默认歌词时间偏移" : "Default lyric offset",
                    detail: isZH ? "切歌时自动应用，用于补偿蓝牙耳机或音频管线延迟" : "Applied automatically to each new track to compensate for audio delay"
                ) {
                    HStack(spacing: 8) {
                        Text(String(format: "%+.1fs", music.defaultLyricOffset))
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(minWidth: 44, alignment: .trailing)
                        Stepper("", value: $music.defaultLyricOffset, in: -3.0...3.0, step: 0.1)
                            .labelsHidden()
                        if abs(music.defaultLyricOffset) >= 0.05 {
                            Button(isZH ? "归零" : "Reset") {
                                music.defaultLyricOffset = 0
                            }
                            .buttonStyle(.main)
                        }
                    }
                }
                CardStatusRow(
                    title: L10n.text("widgets.music.accessibility_row"),
                    state: L10n.text(music.isAccessibilityTrusted ? "widgets.music.accessibility_ok" : "widgets.music.accessibility_needed"),
                    tint: music.isAccessibilityTrusted ? MainPalette.positive : MainPalette.attention,
                    detail: L10n.text("widgets.music.accessibility_detail")
                ) {
                    if !music.isAccessibilityTrusted {
                        Button(L10n.text("widgets.music.grant_accessibility")) {
                            music.openAccessibilitySettings()
                        }
                        .buttonStyle(.main)
                    } else {
                        Button(L10n.text("common.refresh")) {
                            music.refreshAccessibilityStatus()
                        }
                        .buttonStyle(.main)
                    }
                }
                if dismissedAXHint && !music.isAccessibilityTrusted {
                    CardRow(title: isZH ? "辅助功能提示横幅已隐藏" : "Accessibility banner dismissed") {
                        Button(isZH ? "重新显示提示" : "Show Banner Again") {
                            dismissedAXHint = false
                        }
                        .buttonStyle(.main)
                    }
                }
                CardRow(title: L10n.text("widgets.music.clear_cache")) {
                    Button(L10n.text("widgets.music.clear_cache_action")) {
                        music.clearLyricsCache()
                    }
                    .buttonStyle(.main)
                }
            }
        }

        // MARK: Weather
        MainCard(
            title: L10n.text("widgets.weather.section"),
            footer: L10n.text("widgets.weather.footer")
        ) {
            CardToggle(
                title: L10n.text("widgets.weather.enable"),
                detail: L10n.text("widgets.weather.enable_detail"),
                isOn: $weather.isEnabled
            )
            if weather.isEnabled {
                CardToggle(
                    title: L10n.text("widgets.weather.collapsed"),
                    isOn: $weather.showsInCollapsedBar
                )
                CardPicker(
                    title: L10n.text("widgets.weather.location_mode"),
                    selection: $weather.locationMode,
                    options: WeatherLocationMode.allCases.map { ($0, $0.label) }
                )
                if weather.locationMode == .manual {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack(spacing: 8) {
                            TextField(L10n.text("widgets.weather.city_placeholder"), text: $cityQuery)
                                .textFieldStyle(.roundedBorder)
                                .onSubmit { performCitySearch(cityQuery) }
                                .onChange(of: cityQuery) { _, value in
                                    scheduleCitySearch(value)
                                }
                            if isSearchingCities {
                                ProgressView().controlSize(.small)
                            }
                            Button(L10n.text("widgets.weather.search_city")) {
                                performCitySearch(cityQuery)
                            }
                            .buttonStyle(.main)
                            .disabled(cityQuery.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        }
                        if let selected = weather.manualCity {
                            HStack(spacing: 6) {
                                Image(systemName: "mappin.and.ellipse")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(.secondary)
                                Text(L10n.text("widgets.weather.selected_city", selected.displayLabel))
                                    .font(.system(size: 12))
                                    .foregroundStyle(.secondary)
                            }
                        }
                        if !searchResults.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                ForEach(searchResults) { city in
                                    Button {
                                        weather.selectManualCity(city)
                                        cityQuery = city.name
                                        searchResults = []
                                    } label: {
                                        HStack {
                                            Text(city.displayLabel)
                                                .font(.system(size: 12.5))
                                            Spacer()
                                            if weather.manualCity?.id == city.id {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 11, weight: .semibold))
                                            }
                                        }
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(MainPalette.fill, in: RoundedRectangle(cornerRadius: 7, style: .continuous))
                                    }
                                    .buttonStyle(.plain)
                                }
                            }
                        }
                    }
                }
                CardPicker(
                    title: L10n.text("widgets.weather.unit"),
                    selection: $weather.unit,
                    options: WeatherTemperatureUnit.allCases.map { ($0, $0.symbol) }
                )
                CardRow(
                    title: L10n.text("widgets.weather.status"),
                    detail: weatherStatusText
                ) {
                    Button(L10n.text("common.refresh")) {
                        weather.refresh(force: true)
                    }
                    .buttonStyle(.main)
                    .disabled(weather.isRefreshing)
                }
            }
        }

        // MARK: Todo List
        MainCard(
            title: L10n.text("widgets.todo.section"),
            footer: L10n.text("widgets.todo.footer")
        ) {
            CardToggle(
                title: L10n.text("widgets.todo.enable"),
                detail: L10n.text("widgets.todo.enable_detail"),
                isOn: $todo.isEnabled
            )
            if todo.isEnabled {
                CardToggle(
                    title: L10n.text("widgets.todo.show_completed_setting"),
                    isOn: $todo.showsCompleted
                )
                CardRow(
                    title: L10n.text("widgets.todo.summary", todo.openCount, todo.completedCount)
                ) {
                    if todo.completedCount > 0 {
                        Button(L10n.text("widgets.todo.clear_done")) {
                            todo.clearCompleted()
                        }
                        .buttonStyle(.main)
                    }
                }
            }
        }

        // MARK: Calendar & Clock
        MainCard(
            title: isZH ? "日历与时钟" : "Calendar & Clock",
            footer: isZH ? "显示实时时钟、农历日期、交互月历，并可读取系统「日历」的近期日程；每周起始日同时作用于首页点阵月历与日历详情。" : "Displays a live clock, interactive calendar and upcoming macOS Calendar events. Week start syncs to both Home and Calendar views."
        ) {
            CardToggle(
                title: isZH ? "启用日历与时钟卡片" : "Show calendar & clock widget",
                isOn: $calendar.isEnabled
            )
            if calendar.isEnabled {
                CardPicker(
                    title: isZH ? "每周起始日" : "Week starts on",
                    selection: $calendar.weekStartsOnMonday,
                    options: [
                        (true, isZH ? "周一" : "Monday"),
                        (false, isZH ? "周日" : "Sunday")
                    ]
                )
                CardToggle(
                    title: isZH ? "使用 24 小时制" : "Use 24-hour clock",
                    isOn: $calendar.uses24HourClock
                )
                CardToggle(
                    title: isZH ? "显示农历日期" : "Show lunar calendar date",
                    isOn: $calendar.showsLunarDate
                )
                CardStatusRow(
                    title: isZH ? "系统日历权限" : "Calendar access",
                    state: calendar.calendarAuthorized ? (isZH ? "已连接" : "Connected") : (isZH ? "未连接" : "Not connected"),
                    tint: calendar.calendarAuthorized ? MainPalette.positive : .secondary
                ) {
                    if !calendar.calendarAuthorized {
                        Button(isZH ? "连接系统日历" : "Connect Calendar") {
                            calendar.requestCalendarAccess()
                        }
                        .buttonStyle(.main)
                    } else {
                        Button(L10n.text("common.refresh")) {
                            calendar.reloadEvents()
                        }
                        .buttonStyle(.main)
                    }
                }
            }
        }

        // MARK: Focus Timer & System Tools
        MainCard(
            title: isZH ? "番茄钟、速记与系统监控" : "Focus Timer, Notes & System Monitor",
            footer: isZH ? "计时结束时会弹出灵动岛完成横幅并发送系统通知；同时提供 CPU/内存/电池监控与本地速记便签。" : "Shows a completion banner and system notification when a session ends, plus live CPU/RAM/Battery stats and a quick scratchpad."
        ) {
            CardToggle(
                title: isZH ? "启用专注与系统工具页" : "Show focus & system tools tab",
                isOn: $focusTools.isEnabled
            )
            if focusTools.isEnabled {
                CardToggle(
                    title: isZH ? "在折叠栏显示番茄钟倒计时" : "Show countdown in collapsed bar",
                    isOn: $focusTools.showsTimerInCollapsedBar
                )
                CardToggle(
                    title: isZH ? "计时结束播放提示音" : "Play completion sound",
                    isOn: $focusTools.playsCompletionSound
                )
                CardRow(title: isZH ? "默认专注时长" : "Default focus duration") {
                    HStack(spacing: 8) {
                        Text(isZH ? "\(focusTools.customFocusMinutes) 分钟" : "\(focusTools.customFocusMinutes) min")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(minWidth: 52, alignment: .trailing)
                        Stepper("", value: $focusTools.customFocusMinutes, in: 5...90, step: 5)
                            .labelsHidden()
                    }
                }
                CardRow(title: isZH ? "默认短休时长" : "Default short break") {
                    HStack(spacing: 8) {
                        Text(isZH ? "\(focusTools.customBreakMinutes) 分钟" : "\(focusTools.customBreakMinutes) min")
                            .font(.system(size: 12.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .frame(minWidth: 52, alignment: .trailing)
                        Stepper("", value: $focusTools.customBreakMinutes, in: 1...30, step: 1)
                            .labelsHidden()
                    }
                }
            }
        }

        // MARK: File Shelf
        MainCard(
            title: isZH ? "灵动文件暂存托盘" : "File Staging Shelf",
            footer: isZH ? "支持将文件直接拖到折叠状态的灵动岛（自动展开进入暂存页）临时中转，并可直接拖出或一键隔空投送（AirDrop）。" : "Drag files directly onto the collapsed island to auto-open the shelf, stage files temporarily, drag them back out, or share via AirDrop."
        ) {
            CardToggle(
                title: isZH ? "启用文件暂存托盘" : "Show file shelf tab",
                isOn: $fileShelf.isEnabled
            )
            if fileShelf.isEnabled && !fileShelf.items.isEmpty {
                CardRow(title: isZH ? "当前已暂存 \(fileShelf.items.count) 个文件" : "\(fileShelf.items.count) staged files") {
                    Button(isZH ? "清空暂存" : "Clear Shelf") {
                        fileShelf.clearAll()
                    }
                    .buttonStyle(.main)
                }
            }
        }
    }

    private var weatherStatusText: String {
        if let snapshot = weather.snapshot {
            return "\(snapshot.cityName) · \(WMOWeather.description(for: snapshot.weatherCode)) \(weather.unit.formatted(snapshot.temperatureC, includeUnit: true))"
        }
        return weather.errorMessage ?? L10n.text("widgets.weather.loading")
    }

    private func scheduleCitySearch(_ query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else {
            searchResults = []
            isSearchingCities = false
            return
        }
        searchTask = Task {
            try? await Task.sleep(nanoseconds: 350_000_000)
            guard !Task.isCancelled else { return }
            performCitySearch(trimmed)
        }
    }

    private func performCitySearch(_ query: String) {
        searchTask?.cancel()
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        isSearchingCities = true
        searchTask = Task {
            let found = await OpenMeteoClient.searchCities(query: trimmed)
            guard !Task.isCancelled else { return }
            await MainActor.run {
                self.searchResults = found
                self.isSearchingCities = false
            }
        }
    }
}
