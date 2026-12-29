import Combine
import CoreGraphics
import EventKit
import Foundation
import PacerCore
import SwiftUI

// MARK: - Models

struct CalendarEventItem: Identifiable, Equatable, Sendable {
    let id: String
    let title: String
    let startDate: Date
    let endDate: Date
    let isAllDay: Bool
    let calendarColorHex: String?

    init(
        id: String,
        title: String,
        startDate: Date,
        endDate: Date,
        isAllDay: Bool = false,
        calendarColorHex: String? = nil
    ) {
        self.id = id
        self.title = title
        self.startDate = startDate
        self.endDate = endDate
        self.isAllDay = isAllDay
        self.calendarColorHex = calendarColorHex
    }

    var accentColor: Color {
        if let hex = calendarColorHex, let parsed = Self.color(fromHex: hex) {
            return parsed
        }
        return CalendarClockTheme.accent
    }

    static func color(fromHex hex: String) -> Color? {
        let cleaned = hex.trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let red = Double((value >> 16) & 0xFF) / 255.0
        let green = Double((value >> 8) & 0xFF) / 255.0
        let blue = Double(value & 0xFF) / 255.0
        return Color(red: red, green: green, blue: blue)
    }

    static func hexString(from cgColor: CGColor?) -> String? {
        guard let cgColor else { return nil }
        let resolved: CGColor
        if let srgb = CGColorSpace(name: CGColorSpace.sRGB),
           let converted = cgColor.converted(to: srgb, intent: .defaultIntent, options: nil) {
            resolved = converted
        } else {
            resolved = cgColor
        }
        guard let components = resolved.components, !components.isEmpty else { return nil }
        let r: CGFloat
        let g: CGFloat
        let b: CGFloat
        if components.count >= 3 {
            r = components[0]
            g = components[1]
            b = components[2]
        } else {
            r = components[0]
            g = components[0]
            b = components[0]
        }
        let red = Int((min(max(r, 0), 1) * 255.0).rounded())
        let green = Int((min(max(g, 0), 1) * 255.0).rounded())
        let blue = Int((min(max(b, 0), 1) * 255.0).rounded())
        return String(format: "#%02X%02X%02X", red, green, blue)
    }
}

// MARK: - Controller

@MainActor
final class CalendarClockController: ObservableObject {
    static let enabledKey = "widgetCalendarEnabled"
    static let weekStartsMondayKey = "widgetCalendarWeekStartsMonday"
    static let uses24HourKey = "widgetCalendar24Hour"
    static let showsLunarKey = "widgetCalendarShowsLunar"

    @Published var isEnabled: Bool {
        didSet {
            defaults.set(isEnabled, forKey: Self.enabledKey)
            onChange?()
        }
    }
    @Published var weekStartsOnMonday: Bool {
        didSet {
            defaults.set(weekStartsOnMonday, forKey: Self.weekStartsMondayKey)
            onChange?()
        }
    }
    @Published var uses24HourClock: Bool {
        didSet {
            defaults.set(uses24HourClock, forKey: Self.uses24HourKey)
            onChange?()
        }
    }
    @Published var showsLunarDate: Bool {
        didSet {
            defaults.set(showsLunarDate, forKey: Self.showsLunarKey)
            onChange?()
        }
    }
    @Published private(set) var now: Date = Date()
    @Published private(set) var upcomingEvents: [CalendarEventItem] = []
    @Published private(set) var calendarAuthorized: Bool = false
    @Published var displayedMonth: Date = Date()

    var onChange: (() -> Void)?

    private let defaults: UserDefaults
    private let demo: Bool
    private var eventStore: EKEventStore?
    private var clockTask: Task<Void, Never>?
    private var lastEventRefresh: Date = .distantPast
    private var isRequestingAccess: Bool = false

    private static let chineseMonths = [
        "正月", "二月", "三月", "四月", "五月", "六月",
        "七月", "八月", "九月", "十月", "十一月", "腊月"
    ]
    private static let chineseDays = [
        "初一", "初二", "初三", "初四", "初五", "初六", "初七", "初八", "初九", "初十",
        "十一", "十二", "十三", "十四", "十五", "十六", "十七", "十八", "十九", "二十",
        "廿一", "廿二", "廿三", "廿四", "廿五", "廿六", "廿七", "廿八", "廿九", "三十"
    ]
    private static let chineseWeekdays = ["星期日", "星期一", "星期二", "星期三", "星期四", "星期五", "星期六"]
    private static let chineseShortWeekdays = ["周日", "周一", "周二", "周三", "周四", "周五", "周六"]
    private static let englishWeekdays = ["Sunday", "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday"]
    private static let englishShortWeekdays = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    private static let englishShortMonths = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"]
    private static let englishFullMonths = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December"
    ]

    init(defaults: UserDefaults = .standard, demo: Bool = false) {
        self.defaults = defaults
        self.demo = demo
        self.isEnabled = defaults.object(forKey: Self.enabledKey) == nil
            ? true
            : defaults.bool(forKey: Self.enabledKey)
        self.weekStartsOnMonday = defaults.object(forKey: Self.weekStartsMondayKey) == nil
            ? true
            : defaults.bool(forKey: Self.weekStartsMondayKey)
        self.uses24HourClock = defaults.object(forKey: Self.uses24HourKey) == nil
            ? true
            : defaults.bool(forKey: Self.uses24HourKey)
        self.showsLunarDate = defaults.object(forKey: Self.showsLunarKey) == nil
            ? true
            : defaults.bool(forKey: Self.showsLunarKey)
        let current = Date()
        self.now = current
        self.displayedMonth = current
        if demo {
            self.calendarAuthorized = true
            self.upcomingEvents = Self.makeDemoEvents(reference: current)
        } else {
            self.calendarAuthorized = Self.isEventStoreAuthorized()
        }
    }

    func start() {
        let current = Date()
        now = current
        reloadEvents()

        clockTask?.cancel()
        clockTask = Task { [weak self] in
            while !Task.isCancelled {
                let interval = Date().timeIntervalSinceReferenceDate
                let delay = max(0.05, 1.0 - (interval - floor(interval)))
                do {
                    try await Task.sleep(for: .seconds(delay))
                } catch {
                    break
                }
                guard let self, !Task.isCancelled else { break }
                self.handleClockTick()
            }
        }
    }

    func stop() {
        clockTask?.cancel()
        clockTask = nil
    }

    func requestCalendarAccess() {
        if demo {
            calendarAuthorized = true
            upcomingEvents = Self.makeDemoEvents(reference: now)
            onChange?()
            return
        }
        guard !isRequestingAccess else { return }
        isRequestingAccess = true
        Task { [weak self] in
            let granted = await Self.requestSystemCalendarAccess()
            guard let self else { return }
            self.isRequestingAccess = false
            self.calendarAuthorized = granted || Self.isEventStoreAuthorized()
            if self.calendarAuthorized {
                self.eventStore = EKEventStore()
                self.reloadEvents()
            } else {
                self.onChange?()
            }
        }
    }

    func reloadEvents() {
        let current = Date()
        lastEventRefresh = current

        if demo {
            let events = Self.makeDemoEvents(reference: current)
            let changed = !calendarAuthorized || upcomingEvents != events
            calendarAuthorized = true
            upcomingEvents = events
            if changed { onChange?() }
            return
        }

        let authorized = Self.isEventStoreAuthorized()
        if !authorized {
            let changed = calendarAuthorized || !upcomingEvents.isEmpty
            calendarAuthorized = false
            upcomingEvents = []
            if changed { onChange?() }
            return
        }

        let store = eventStore ?? {
            let created = EKEventStore()
            eventStore = created
            return created
        }()

        let calendar = Calendar.current
        let windowStart = calendar.startOfDay(for: current)
        let windowEnd = calendar.date(byAdding: .day, value: 7, to: current)
            ?? current.addingTimeInterval(7 * 86_400)
        let predicate = store.predicateForEvents(withStart: windowStart, end: windowEnd, calendars: nil)
        let rawEvents = store.events(matching: predicate)
        let fallbackTitle = Self.isChinese ? "无标题日程" : "Untitled Event"

        let mapped: [CalendarEventItem] = rawEvents.compactMap { event in
            guard let startDate = event.startDate, let endDate = event.endDate else { return nil }
            if event.isAllDay {
                let endOfDay = calendar.isDate(startDate, inSameDayAs: current)
                    || endDate > current
                guard endOfDay else { return nil }
            } else {
                guard endDate > current else { return nil }
            }
            let trimmedTitle = (event.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let title = trimmedTitle.isEmpty ? fallbackTitle : trimmedTitle
            let baseID = event.eventIdentifier ?? "\(title)-\(Int(startDate.timeIntervalSince1970))"
            let uniqueID = "\(baseID)-\(Int(startDate.timeIntervalSince1970))"
            return CalendarEventItem(
                id: uniqueID,
                title: title,
                startDate: startDate,
                endDate: endDate,
                isAllDay: event.isAllDay,
                calendarColorHex: CalendarEventItem.hexString(from: event.calendar?.cgColor)
            )
        }
        .sorted { lhs, rhs in
            if lhs.startDate != rhs.startDate { return lhs.startDate < rhs.startDate }
            if lhs.isAllDay != rhs.isAllDay { return lhs.isAllDay && !rhs.isAllDay }
            return lhs.title.localizedStandardCompare(rhs.title) == .orderedAscending
        }

        let changed = !calendarAuthorized || upcomingEvents != mapped
        calendarAuthorized = true
        upcomingEvents = mapped
        if changed { onChange?() }
    }

    func shiftMonth(_ delta: Int) {
        if let updated = Calendar.current.date(byAdding: .month, value: delta, to: displayedMonth) {
            displayedMonth = updated
        }
    }

    func jumpToToday() {
        displayedMonth = now
    }

    // MARK: - Formatted Date & Time Helpers

    var hourString: String {
        let hour24 = Calendar.current.component(.hour, from: now)
        if uses24HourClock {
            return String(format: "%02d", hour24)
        }
        let hour12 = hour24 % 12 == 0 ? 12 : hour24 % 12
        return String(format: "%d", hour12)
    }

    var minuteString: String {
        let minute = Calendar.current.component(.minute, from: now)
        return String(format: "%02d", minute)
    }

    var amPmString: String? {
        guard !uses24HourClock else { return nil }
        let hour = Calendar.current.component(.hour, from: now)
        let isPM = hour >= 12
        if Self.isChinese {
            return isPM ? "下午" : "上午"
        }
        return isPM ? "PM" : "AM"
    }

    var timeString: String {
        "\(hourString):\(minuteString)"
    }

    var secondsString: String {
        let second = Calendar.current.component(.second, from: now)
        return String(format: ":%02d", second)
    }

    var dateString: String {
        let comps = Calendar.current.dateComponents([.month, .day], from: now)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        if Self.isChinese {
            return "\(month)月\(day)日"
        }
        let monthIndex = min(max(month - 1, 0), Self.englishShortMonths.count - 1)
        return "\(Self.englishShortMonths[monthIndex]) \(day)"
    }

    var weekdayString: String {
        let weekday = Calendar.current.component(.weekday, from: now)
        let index = min(max(weekday - 1, 0), 6)
        return Self.isChinese ? Self.chineseWeekdays[index] : Self.englishWeekdays[index]
    }

    var shortWeekdayString: String {
        let weekday = Calendar.current.component(.weekday, from: now)
        let index = min(max(weekday - 1, 0), 6)
        return Self.isChinese ? Self.chineseShortWeekdays[index] : Self.englishShortWeekdays[index]
    }

    var lunarDateString: String? {
        guard showsLunarDate, let short = lunarShortDateString else { return nil }
        return "农历\(short)"
    }

    var lunarShortDateString: String? {
        guard showsLunarDate, Self.isChinese else { return nil }
        var chinese = Calendar(identifier: .chinese)
        chinese.timeZone = Calendar.current.timeZone
        let comps = chinese.dateComponents([.month, .day], from: now)
        guard let month = comps.month, let day = comps.day,
              (1...Self.chineseMonths.count).contains(month),
              (1...Self.chineseDays.count).contains(day) else {
            return nil
        }
        let leapPrefix = (comps.isLeapMonth == true) ? "闰" : ""
        return "\(leapPrefix)\(Self.chineseMonths[month - 1])\(Self.chineseDays[day - 1])"
    }

    var displayedMonthTitle: String {
        let comps = Calendar.current.dateComponents([.year, .month], from: displayedMonth)
        let year = comps.year ?? 2026
        let month = comps.month ?? 1
        if Self.isChinese {
            return "\(year)年\(month)月"
        }
        let index = min(max(month - 1, 0), Self.englishFullMonths.count - 1)
        return "\(Self.englishFullMonths[index]) \(year)"
    }

    var isDisplayingCurrentMonth: Bool {
        Calendar.current.isDate(displayedMonth, equalTo: now, toGranularity: .month)
    }

    var nextUpcomingEvent: CalendarEventItem? {
        upcomingEvents.first
    }

    func formattedEventTime(_ item: CalendarEventItem, compact: Bool = false) -> String {
        let calendar = Calendar.current
        let isToday = calendar.isDate(item.startDate, inSameDayAs: now)
        let isTomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: now))
            .map { calendar.isDate(item.startDate, inSameDayAs: $0) } ?? false

        if item.isAllDay {
            let allDayText = Self.isChinese ? "全天" : "All-day"
            if isToday { return allDayText }
            if isTomorrow { return Self.isChinese ? "明天 \(allDayText)" : "Tmrw" }
            return shortDayLabel(for: item.startDate)
        }

        let start = clockHM(for: item.startDate)
        if isToday {
            if compact { return start }
            let end = clockHM(for: item.endDate)
            return "\(start)–\(end)"
        }
        if isTomorrow {
            return Self.isChinese ? "明天 \(start)" : "Tmrw \(start)"
        }
        return "\(shortDayLabel(for: item.startDate)) \(start)"
    }

    // MARK: - Private Helpers

    private static var isChinese: Bool {
        L10n.language == .simplifiedChinese
    }

    private func handleClockTick() {
        let previous = now
        let current = Date()
        now = current

        let crossedDay = !Calendar.current.isDate(previous, inSameDayAs: current)
        if crossedDay {
            if Calendar.current.isDate(displayedMonth, equalTo: previous, toGranularity: .month) {
                displayedMonth = current
            }
            reloadEvents()
        } else if current.timeIntervalSince(lastEventRefresh) >= 300 {
            reloadEvents()
        }
    }

    private func clockHM(for date: Date) -> String {
        let comps = Calendar.current.dateComponents([.hour, .minute], from: date)
        return String(format: "%02d:%02d", comps.hour ?? 0, comps.minute ?? 0)
    }

    private func shortDayLabel(for date: Date) -> String {
        let comps = Calendar.current.dateComponents([.month, .day], from: date)
        let month = comps.month ?? 1
        let day = comps.day ?? 1
        if Self.isChinese {
            return "\(month)/\(day)"
        }
        let index = min(max(month - 1, 0), Self.englishShortMonths.count - 1)
        return "\(Self.englishShortMonths[index]) \(day)"
    }

    private nonisolated static func isEventStoreAuthorized() -> Bool {
        EKEventStore.authorizationStatus(for: .event) == .fullAccess
    }

    private nonisolated static func requestSystemCalendarAccess() async -> Bool {
        let store = EKEventStore()
        do {
            return try await store.requestFullAccessToEvents()
        } catch {
            return false
        }
    }

    private static func makeDemoEvents(reference: Date) -> [CalendarEventItem] {
        let calendar = Calendar.current
        let baseMinute = calendar.date(bySetting: .second, value: 0, of: reference) ?? reference
        let firstStart = calendar.date(byAdding: .minute, value: 40, to: baseMinute)
            ?? reference.addingTimeInterval(2_400)
        let firstEnd = calendar.date(byAdding: .minute, value: 45, to: firstStart)
            ?? firstStart.addingTimeInterval(2_700)
        let secondStart = calendar.date(byAdding: .hour, value: 3, to: baseMinute)
            ?? reference.addingTimeInterval(10_800)
        let secondEnd = calendar.date(byAdding: .hour, value: 1, to: secondStart)
            ?? secondStart.addingTimeInterval(3_600)

        return [
            CalendarEventItem(
                id: "demo-event-1",
                title: isChinese ? "产品设计评审" : "Design Review",
                startDate: firstStart,
                endDate: firstEnd,
                isAllDay: false,
                calendarColorHex: "#5E7CE2"
            ),
            CalendarEventItem(
                id: "demo-event-2",
                title: isChinese ? "周度技术同步" : "Weekly Engineering Sync",
                startDate: secondStart,
                endDate: secondEnd,
                isAllDay: false,
                calendarColorHex: "#34C759"
            )
        ]
    }
}

// MARK: - Theme Tokens

private enum CalendarClockTheme {
    static var accent: Color {
        PacerPalette.light
            ? Color(red: 0.27, green: 0.36, blue: 0.84)
            : Color(red: 0.45, green: 0.56, blue: 1.0)
    }

    static var accentDeep: Color {
        PacerPalette.light
            ? Color(red: 0.21, green: 0.29, blue: 0.72)
            : Color(red: 0.31, green: 0.42, blue: 0.92)
    }

    static func ambientGradient(hovered: Bool = false) -> LinearGradient {
        let isLight = PacerPalette.light
        let top = isLight
            ? Color(red: 0.28, green: 0.36, blue: 0.80).opacity(hovered ? 0.13 : 0.08)
            : Color(red: 0.38, green: 0.47, blue: 0.92).opacity(hovered ? 0.18 : 0.12)
        let bottom = isLight
            ? Color(red: 0.25, green: 0.31, blue: 0.52).opacity(hovered ? 0.06 : 0.03)
            : Color(red: 0.20, green: 0.25, blue: 0.46).opacity(hovered ? 0.10 : 0.05)
        return LinearGradient(colors: [top, bottom], startPoint: .topLeading, endPoint: .bottomTrailing)
    }

    static func borderColor(hovered: Bool = false) -> Color {
        if hovered {
            return accent.opacity(PacerPalette.light ? 0.32 : 0.38)
        }
        return PacerPalette.hairline
    }

    static var amber: Color {
        PacerPalette.light
            ? Color(red: 0.92, green: 0.545, blue: 0.0)
            : Color(red: 1.0, green: 0.624, blue: 0.039)
    }

    static var todayFill: LinearGradient {
        LinearGradient(
            colors: [
                amber,
                PacerPalette.light
                    ? Color(red: 0.85, green: 0.42, blue: 0.0)
                    : Color(red: 1.0, green: 0.48, blue: 0.02)
            ],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

// MARK: - Overview Tile (76pt)

struct ClockCalendarOverviewTile: View {
    @ObservedObject var calendar: CalendarClockController
    let openDetail: () -> Void

    @State private var isHovered = false

    private var isChinese: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 14, style: .continuous)
        Button(action: openDetail) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 1) {
                        HStack(alignment: .firstTextBaseline, spacing: 0) {
                            Text(calendar.hourString)
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(PacerPalette.primary)
                            Text(":\(calendar.minuteString)")
                                .font(.system(size: 20, weight: .bold, design: .rounded))
                                .monospacedDigit()
                                .foregroundStyle(PacerPalette.primary)
                        }
                        Text(calendar.secondsString)
                            .font(.system(size: 11.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.tertiary)
                        if let amPm = calendar.amPmString {
                            Text(amPm)
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .foregroundStyle(PacerPalette.tertiary)
                                .padding(.leading, 2)
                        }
                    }
                    .fixedSize()

                    Spacer(minLength: 4)

                    Text(compactDateLine)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PacerPalette.secondary)
                        .lineLimit(1)
                        .truncationMode(.tail)
                }

                Spacer(minLength: 6)

                bottomRow
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76, alignment: .leading)
            .background {
                ZStack {
                    shape.fill(PacerPalette.fill)
                    shape.fill(CalendarClockTheme.ambientGradient(hovered: isHovered))
                }
            }
            .overlay {
                shape.strokeBorder(CalendarClockTheme.borderColor(hovered: isHovered), lineWidth: 1)
            }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityLabel(accessibilitySummary)
    }

    @ViewBuilder
    private var bottomRow: some View {
        if let nextEvent = calendar.nextUpcomingEvent {
            HStack(spacing: 6) {
                RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                    .fill(nextEvent.accentColor)
                    .frame(width: 2.5, height: 11)

                Text(calendar.formattedEventTime(nextEvent, compact: true))
                    .font(.system(size: 10.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.secondary)
                    .fixedSize()

                Text(nextEvent.title)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)

                Spacer(minLength: 0)
            }
        } else if let lunar = calendar.lunarShortDateString {
            HStack(spacing: 5) {
                Image(systemName: "moon.stars.fill")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(CalendarClockTheme.accent)
                Text(lunar)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        } else {
            HStack(spacing: 5) {
                Image(systemName: "calendar")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(CalendarClockTheme.accent)
                Text(calendar.calendarAuthorized
                     ? (isChinese ? "近期暂无日程" : "No upcoming events")
                     : (isChinese ? "查看日历与日程" : "Open calendar"))
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PacerPalette.tertiary)
                    .lineLimit(1)
                Spacer(minLength: 0)
            }
        }
    }

    private var compactDateLine: String {
        isChinese
            ? "\(calendar.dateString) \(calendar.shortWeekdayString)"
            : "\(calendar.dateString) · \(calendar.shortWeekdayString)"
    }

    private var accessibilitySummary: String {
        let time = [calendar.timeString + calendar.secondsString, calendar.amPmString]
            .compactMap { $0 }
            .joined(separator: " ")
        return "\(time), \(calendar.dateString) \(calendar.weekdayString)"
    }
}

// MARK: - Detail View (Borderless 3-Zone Panoramic NookX Stage)

struct CalendarDetailView: View {
    @ObservedObject var calendar: CalendarClockController

    @State private var selectedDate: Date?
    @State private var hoveredConnect = false
    @State private var hoveredToday = false

    private var isChinese: Bool { L10n.language == .simplifiedChinese }

    private var weekdaySymbols: [String] {
        if calendar.weekStartsOnMonday {
            return isChinese
                ? ["一", "二", "三", "四", "五", "六", "日"]
                : ["M", "T", "W", "T", "F", "S", "S"]
        }
        return isChinese
            ? ["日", "一", "二", "三", "四", "五", "六"]
            : ["S", "M", "T", "W", "T", "F", "S"]
    }

    private var todayWeekdayColumnIndex: Int {
        // Calendar weekday: 1 = Sun ... 7 = Sat.
        let weekday = Calendar.current.component(.weekday, from: calendar.now)
        if calendar.weekStartsOnMonday {
            return (weekday + 5) % 7
        }
        return (weekday + 6) % 7
    }

    private let gridColumns = Array(repeating: GridItem(.flexible(), spacing: 2), count: 7)

    var body: some View {
        HStack(alignment: .center, spacing: 11) {
            clockZone
                .frame(width: 174, height: 164)

            PanoramicVerticalDivider()

            monthGridZone
                .frame(width: 232, height: 164)

            PanoramicVerticalDivider()

            scheduleZone
                .frame(minWidth: 160, maxWidth: .infinity, minHeight: 164, maxHeight: 164, alignment: .topLeading)
        }
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .padding(.horizontal, IslandMetrics.rowInset)
        .padding(.vertical, 2)
    }

    // MARK: - Zone 1 (Left, ~174pt): Iconic Nook X Dual-Tone Live Clock

    private var clockZone: some View {
        ZStack(alignment: .center) {
            ClockAmbientGlow()
                .allowsHitTesting(false)

            VStack(alignment: .center, spacing: 0) {
                Spacer(minLength: 0)

                HStack(alignment: .lastTextBaseline, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 0) {
                        Text(calendar.hourString)
                            .font(.system(size: 38, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.primary)
                        Text(":\(calendar.minuteString)")
                            .font(.system(size: 38, weight: .heavy, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(CalendarClockTheme.amber)
                    }
                    VStack(alignment: .leading, spacing: 1) {
                        if let amPm = calendar.amPmString {
                            Text(amPm)
                                .font(.system(size: 10, weight: .semibold, design: .rounded))
                                .foregroundStyle(PacerPalette.secondary)
                        }
                        Text(calendar.secondsString)
                            .font(.system(size: 13, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.tertiary)
                    }
                }
                .fixedSize()

                Spacer().frame(height: 7)

                Text("\(calendar.dateString) · \(calendar.weekdayString)")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .multilineTextAlignment(.center)

                if let lunar = calendar.lunarDateString {
                    Spacer().frame(height: 8)

                    HStack(spacing: 4) {
                        Image(systemName: "moon.stars.fill")
                            .font(.system(size: 9, weight: .medium))
                            .foregroundStyle(CalendarClockTheme.amber)
                        Text(lunar)
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(PacerPalette.primary.opacity(0.88))
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8.5)
                    .padding(.vertical, 3.5)
                    .background(
                        Capsule()
                            .fill(PacerPalette.fill.opacity(PacerPalette.light ? 0.85 : 0.72))
                    )
                    .overlay(
                        Capsule()
                            .strokeBorder(PacerPalette.hairline, lineWidth: 0.75)
                    )
                    .fixedSize()
                }

                Spacer(minLength: 0)
            }
            .frame(maxWidth: .infinity, alignment: .center)
            .padding(.horizontal, 6)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    // MARK: - Zone 2 (Center, ~236pt): Airy Interactive Monthly Calendar Grid

    private var monthGridZone: some View {
        let days = makeMonthGridDays()
        let showTodayColumnHighlight = calendar.isDisplayingCurrentMonth
        let todayCol = todayWeekdayColumnIndex

        return VStack(spacing: 0) {
            HStack(spacing: 4) {
                Text(calendar.displayedMonthTitle)
                    .font(.system(size: 12.5, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                MonthNavIconButton(symbol: "chevron.left", help: isChinese ? "上个月" : "Previous month") {
                    calendar.shiftMonth(-1)
                }

                Button {
                    selectedDate = nil
                    calendar.jumpToToday()
                } label: {
                    Text(isChinese ? "今天" : "Today")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(
                            calendar.isDisplayingCurrentMonth
                                ? PacerPalette.secondary
                                : CalendarClockTheme.amber
                        )
                        .padding(.horizontal, 6.5)
                        .frame(height: 19)
                        .background(
                            Capsule().fill(
                                hoveredToday
                                    ? PacerPalette.hover
                                    : CalendarClockTheme.amber.opacity(calendar.isDisplayingCurrentMonth ? 0.08 : 0.16)
                            )
                        )
                }
                .buttonStyle(.plain)
                .onHover { hoveredToday = $0 }

                MonthNavIconButton(symbol: "chevron.right", help: isChinese ? "下个月" : "Next month") {
                    calendar.shiftMonth(1)
                }
            }
            .frame(height: 22)

            Spacer().frame(height: 5)

            LazyVGrid(columns: gridColumns, spacing: 0) {
                ForEach(Array(weekdaySymbols.enumerated()), id: \.offset) { index, symbol in
                    let isTodayCol = showTodayColumnHighlight && index == todayCol
                    let isWeekendCol = calendar.weekStartsOnMonday
                        ? (index >= 5)
                        : (index == 0 || index == 6)
                    Text(symbol)
                        .font(.system(size: 9.5, weight: .semibold))
                        .foregroundStyle(
                            isTodayCol
                                ? CalendarClockTheme.amber
                                : (isWeekendCol ? PacerPalette.tertiary : PacerPalette.secondary)
                        )
                        .frame(maxWidth: .infinity, minHeight: 14, maxHeight: 14)
                }
            }

            Spacer().frame(height: 5)

            LazyVGrid(columns: gridColumns, spacing: 2.5) {
                ForEach(days) { cell in
                    let isSelected = selectedDate.map { Calendar.current.isDate($0, inSameDayAs: cell.date) } ?? false
                    CalendarDayCellView(cell: cell, isSelected: isSelected) {
                        if cell.isToday || isSelected {
                            selectedDate = nil
                        } else {
                            selectedDate = cell.date
                        }
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    // MARK: - Zone 3 (Right, ~246pt): Clean Schedule Timeline

    private var scheduleZone: some View {
        let visibleEvents = Array(calendar.upcomingEvents.prefix(3))

        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Text(isChinese ? "近期日程" : "Upcoming")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PacerPalette.secondary)

                if calendar.calendarAuthorized && !visibleEvents.isEmpty {
                    Text("\(calendar.upcomingEvents.count)")
                        .font(.system(size: 10, weight: .semibold))
                        .monospacedDigit()
                        .foregroundStyle(PacerPalette.tertiary)
                }

                Spacer(minLength: 4)

                if calendar.calendarAuthorized {
                    MonthNavIconButton(
                        symbol: "arrow.clockwise",
                        help: isChinese ? "刷新日程" : "Refresh events"
                    ) {
                        calendar.reloadEvents()
                    }
                }
            }
            .frame(height: 20)

            Spacer().frame(height: 8)

            if !calendar.calendarAuthorized {
                Spacer(minLength: 0)
                VStack(spacing: 10) {
                    Image(systemName: "calendar.badge.plus")
                        .font(.system(size: 20, weight: .regular))
                        .foregroundStyle(CalendarClockTheme.accent)

                    Button {
                        calendar.requestCalendarAccess()
                    } label: {
                        Text(isChinese ? "连接系统日历" : "Connect Calendar")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PacerPalette.primary)
                            .padding(.horizontal, 14)
                            .padding(.vertical, 6)
                            .background(
                                Capsule().fill(
                                    CalendarClockTheme.accent.opacity(
                                        hoveredConnect
                                            ? (PacerPalette.light ? 0.16 : 0.24)
                                            : (PacerPalette.light ? 0.10 : 0.16)
                                    )
                                )
                            )
                            .overlay(
                                Capsule().strokeBorder(
                                    CalendarClockTheme.accent.opacity(hoveredConnect ? 0.45 : 0.26),
                                    lineWidth: 0.9
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { hoveredConnect = $0 }
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else if visibleEvents.isEmpty {
                Spacer(minLength: 0)
                VStack(spacing: 6) {
                    Image(systemName: "calendar.badge.checkmark")
                        .font(.system(size: 18, weight: .regular))
                        .foregroundStyle(PacerPalette.tertiary)
                    Text(isChinese ? "近期暂无日程" : "No upcoming events")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                }
                .frame(maxWidth: .infinity)
                Spacer(minLength: 0)
            } else {
                VStack(alignment: .leading, spacing: 7) {
                    ForEach(visibleEvents) { item in
                        CalendarTimelineRow(
                            item: item,
                            timeLabel: calendar.formattedEventTime(item)
                        )
                    }
                }
                Spacer(minLength: 0)
            }
        }
        .padding(.horizontal, 2)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    // MARK: - Month Grid Construction

    private func makeMonthGridDays() -> [CalendarGridDay] {
        var cal = Calendar.current
        cal.firstWeekday = calendar.weekStartsOnMonday ? 2 : 1

        let monthComps = cal.dateComponents([.year, .month], from: calendar.displayedMonth)
        guard let firstOfMonth = cal.date(from: monthComps) else { return [] }

        let firstWeekday = cal.component(.weekday, from: firstOfMonth)
        let leadingDays = calendar.weekStartsOnMonday
            ? (firstWeekday + 5) % 7
            : (firstWeekday + 6) % 7
        guard let gridStart = cal.date(byAdding: .day, value: -leadingDays, to: firstOfMonth) else {
            return []
        }

        let eventsByDay: [Date: Color] = calendar.upcomingEvents.reduce(into: [:]) { result, item in
            let day = cal.startOfDay(for: item.startDate)
            if result[day] == nil {
                result[day] = item.accentColor
            }
        }

        var cells: [CalendarGridDay] = []
        cells.reserveCapacity(42)

        for offset in 0..<42 {
            guard let date = cal.date(byAdding: .day, value: offset, to: gridStart) else { continue }
            let dayNumber = cal.component(.day, from: date)
            let weekday = cal.component(.weekday, from: date)
            let isCurrentMonth = cal.isDate(date, equalTo: firstOfMonth, toGranularity: .month)
            let isToday = cal.isDate(date, inSameDayAs: calendar.now)
            let dayStart = cal.startOfDay(for: date)
            cells.append(
                CalendarGridDay(
                    id: offset,
                    date: date,
                    dayNumber: dayNumber,
                    isCurrentMonth: isCurrentMonth,
                    isToday: isToday,
                    isWeekend: weekday == 1 || weekday == 7,
                    eventDotColor: eventsByDay[dayStart]
                )
            )
        }
        return cells
    }
}

private struct ClockAmbientGlow: View {
    var body: some View {
        let isLight = PacerPalette.light
        ZStack {
            RadialGradient(
                colors: [
                    CalendarClockTheme.accent.opacity(isLight ? 0.13 : 0.22),
                    CalendarClockTheme.accent.opacity(isLight ? 0.04 : 0.07),
                    .clear
                ],
                center: UnitPoint(x: 0.44, y: 0.38),
                startRadius: 4,
                endRadius: 88
            )
            RadialGradient(
                colors: [
                    CalendarClockTheme.amber.opacity(isLight ? 0.12 : 0.17),
                    CalendarClockTheme.amber.opacity(isLight ? 0.03 : 0.05),
                    .clear
                ],
                center: UnitPoint(x: 0.62, y: 0.48),
                startRadius: 2,
                endRadius: 74
            )
        }
    }
}

private struct PanoramicVerticalDivider: View {
    var body: some View {
        Rectangle()
            .fill(
                LinearGradient(
                    stops: [
                        .init(color: .clear, location: 0.0),
                        .init(color: PacerPalette.hairline, location: 0.2),
                        .init(color: PacerPalette.hairline, location: 0.8),
                        .init(color: .clear, location: 1.0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1, height: 136)
            .accessibilityHidden(true)
    }
}

private struct CalendarDayCellView: View {
    let cell: CalendarGridDay
    let isSelected: Bool
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            ZStack {
                if cell.isToday {
                    Circle()
                        .fill(CalendarClockTheme.todayFill)
                        .frame(width: 17, height: 17)
                        .shadow(
                            color: CalendarClockTheme.amber.opacity(PacerPalette.light ? 0.36 : 0.62),
                            radius: 4.5,
                            x: 0,
                            y: 0
                        )
                } else if isSelected {
                    Circle()
                        .fill(CalendarClockTheme.amber.opacity(PacerPalette.light ? 0.14 : 0.18))
                        .frame(width: 17, height: 17)
                        .overlay(
                            Circle()
                                .strokeBorder(CalendarClockTheme.amber.opacity(0.62), lineWidth: 0.9)
                        )
                } else if isHovered {
                    Circle()
                        .fill(PacerPalette.hover)
                        .frame(width: 17, height: 17)
                }

                Text("\(cell.dayNumber)")
                    .font(.system(size: 10.5, weight: cell.isToday ? .bold : .medium, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(dayTextColor)

                if let dotColor = cell.eventDotColor, !cell.isToday {
                    Circle()
                        .fill(dotColor)
                        .frame(width: 3.5, height: 3.5)
                        .offset(y: 7.5)
                }
            }
            .frame(width: 20, height: 17)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .frame(maxWidth: .infinity, minHeight: 17, maxHeight: 17)
        .onHover { isHovered = $0 }
    }

    private var dayTextColor: Color {
        if cell.isToday { return .white }
        if !cell.isCurrentMonth { return PacerPalette.tertiary.opacity(0.45) }
        return cell.isWeekend ? PacerPalette.secondary : PacerPalette.primary
    }
}

private struct CalendarTimelineRow: View {
    let item: CalendarEventItem
    let timeLabel: String

    @State private var isHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                .fill(item.accentColor)
                .frame(width: 3, height: 24)
                .shadow(
                    color: item.accentColor.opacity(PacerPalette.light ? 0.28 : 0.55),
                    radius: 4,
                    x: 0,
                    y: 0
                )

            VStack(alignment: .leading, spacing: 1.5) {
                Text(timeLabel)
                    .font(.system(size: 10, weight: .semibold))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)

                Text(item.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }

            Spacer(minLength: 0)
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 3)
        .frame(maxWidth: .infinity, minHeight: 34, maxHeight: 34, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(isHovered ? PacerPalette.hover.opacity(0.55) : .clear)
        )
        .contentShape(Rectangle())
        .onHover { isHovered = $0 }
    }
}

private struct CalendarGridDay: Identifiable {
    let id: Int
    let date: Date
    let dayNumber: Int
    let isCurrentMonth: Bool
    let isToday: Bool
    let isWeekend: Bool
    let eventDotColor: Color?
}

private struct MonthNavIconButton: View {
    let symbol: String
    let help: String
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isHovered ? PacerPalette.primary : PacerPalette.secondary)
                .frame(width: 20, height: 19)
                .background(Circle().fill(isHovered ? PacerPalette.hover : .clear))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}
