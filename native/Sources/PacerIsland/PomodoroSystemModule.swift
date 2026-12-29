import AppKit
import Darwin
import Foundation
import IOKit.ps
import PacerCore
import SwiftUI

// MARK: - Models

enum PomodoroPreset: String, CaseIterable, Identifiable, Sendable {
    case focus25
    case focus15
    case shortBreak
    case longBreak

    var id: String { rawValue }

    var durationSeconds: Int {
        switch self {
        case .focus25: 25 * 60
        case .focus15: 15 * 60
        case .shortBreak: 5 * 60
        case .longBreak: 15 * 60
        }
    }

    var isBreak: Bool {
        switch self {
        case .focus25, .focus15: false
        case .shortBreak, .longBreak: true
        }
    }

    var pillLabel: String {
        switch self {
        case .focus25: "25m"
        case .focus15: "15m"
        case .shortBreak: "5m"
        case .longBreak: L10n.language == .simplifiedChinese ? "长休" : "Long"
        }
    }

    var title: String {
        let zh = L10n.language == .simplifiedChinese
        switch self {
        case .focus25: return zh ? "深度专注" : "Deep Focus"
        case .focus15: return zh ? "短时专注" : "Quick Focus"
        case .shortBreak: return zh ? "短休息" : "Short Break"
        case .longBreak: return zh ? "长休息" : "Long Break"
        }
    }

    var activePhaseLabel: String {
        let zh = L10n.language == .simplifiedChinese
        if isBreak {
            return zh ? "休息中" : "Break"
        }
        return zh ? "专注中" : "Focus"
    }

    var symbol: String {
        isBreak ? "cup.and.saucer.fill" : "timer"
    }
}

struct SystemStatsSnapshot: Equatable, Sendable {
    var cpuPercent: Double
    var memoryPercent: Double
    var memoryUsedGB: Double
    var memoryTotalGB: Double
    var batteryPercent: Int?
    var isCharging: Bool
}

// MARK: - Live System Stats Sampler

private actor SystemStatsSampler {
    private struct CPUTicks: Sendable {
        let user: UInt32
        let system: UInt32
        let idle: UInt32
        let nice: UInt32
    }

    /// Cached send right for the local host port (acquired once for process lifetime).
    private static let hostPort: mach_port_t = mach_host_self()
    private var previousTicks: CPUTicks?

    func sample(withInitialDelta: Bool = false) async -> SystemStatsSnapshot {
        if previousTicks == nil, withInitialDelta {
            previousTicks = Self.readCPUTicks()
            try? await Task.sleep(for: .milliseconds(160))
        }
        let cpu = sampleCPUPercent()
        let memory = Self.readMemoryStats()
        let battery = Self.readBatteryStats()
        return SystemStatsSnapshot(
            cpuPercent: cpu,
            memoryPercent: memory.percent,
            memoryUsedGB: memory.usedGB,
            memoryTotalGB: memory.totalGB,
            batteryPercent: battery.percent,
            isCharging: battery.isCharging
        )
    }

    private func sampleCPUPercent() -> Double {
        guard let current = Self.readCPUTicks() else { return 0 }
        defer { previousTicks = current }
        guard let previous = previousTicks else { return 0 }

        let userDiff = UInt64(current.user &- previous.user)
        let systemDiff = UInt64(current.system &- previous.system)
        let idleDiff = UInt64(current.idle &- previous.idle)
        let niceDiff = UInt64(current.nice &- previous.nice)

        let total = userDiff + systemDiff + idleDiff + niceDiff
        guard total > 0 else { return 0 }
        let busy = userDiff + systemDiff + niceDiff
        return min(100, max(0, (Double(busy) / Double(total)) * 100))
    }

    private static func readCPUTicks() -> CPUTicks? {
        var count = mach_msg_type_number_t(
            MemoryLayout<host_cpu_load_info_data_t>.size / MemoryLayout<integer_t>.size
        )
        var info = host_cpu_load_info_data_t()
        let status: kern_return_t = withUnsafeMutablePointer(to: &info) { infoPtr in
            infoPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics(hostPort, HOST_CPU_LOAD_INFO, intPtr, &count)
            }
        }
        guard status == KERN_SUCCESS else { return nil }
        return CPUTicks(
            user: info.cpu_ticks.0,
            system: info.cpu_ticks.1,
            idle: info.cpu_ticks.2,
            nice: info.cpu_ticks.3
        )
    }

    private static func readMemoryStats() -> (percent: Double, usedGB: Double, totalGB: Double) {
        let totalBytes = ProcessInfo.processInfo.physicalMemory
        let bytesPerGB = 1_073_741_824.0
        let totalGB = Double(totalBytes) / bytesPerGB
        guard totalBytes > 0 else { return (0, 0, 0) }

        var pageSize: vm_size_t = 0
        let pageStatus = host_page_size(hostPort, &pageSize)
        let resolvedPageSize: UInt64 = (pageStatus == KERN_SUCCESS && pageSize > 0)
            ? UInt64(pageSize)
            : UInt64(max(4096, sysconf(_SC_PAGESIZE)))

        var vmStats = vm_statistics64_data_t()
        var count = mach_msg_type_number_t(
            MemoryLayout<vm_statistics64_data_t>.size / MemoryLayout<integer_t>.size
        )
        let status: kern_return_t = withUnsafeMutablePointer(to: &vmStats) { statsPtr in
            statsPtr.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { intPtr in
                host_statistics64(hostPort, HOST_VM_INFO64, intPtr, &count)
            }
        }
        guard status == KERN_SUCCESS else { return (0, 0, totalGB) }

        let usedPages = UInt64(vmStats.active_count)
            + UInt64(vmStats.wire_count)
            + UInt64(vmStats.compressor_page_count)
        let usedBytes = min(totalBytes, usedPages &* resolvedPageSize)
        let usedGB = Double(usedBytes) / bytesPerGB
        let percent = min(100, max(0, (Double(usedBytes) / Double(totalBytes)) * 100))
        return (percent, usedGB, totalGB)
    }

    private static func readBatteryStats() -> (percent: Int?, isCharging: Bool) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef],
              !list.isEmpty else {
            return (nil, false)
        }

        for source in list {
            guard let description = IOPSGetPowerSourceDescription(blob, source)?.takeUnretainedValue() as? [String: Any] else {
                continue
            }
            if let sourceType = description[kIOPSTypeKey] as? String,
               sourceType != kIOPSInternalBatteryType {
                continue
            }
            guard let current = (description[kIOPSCurrentCapacityKey] as? NSNumber)?.intValue,
                  let maximum = (description[kIOPSMaxCapacityKey] as? NSNumber)?.intValue,
                  maximum > 0 else {
                continue
            }

            let percent = min(100, max(0, Int((Double(current) / Double(maximum) * 100).rounded())))
            let isChargingFlag = (description[kIOPSIsChargingKey] as? NSNumber)?.boolValue ?? false
            let powerState = description[kIOPSPowerSourceStateKey] as? String
            let isPluggedIn = powerState == kIOPSACPowerValue
            return (percent, isChargingFlag || isPluggedIn)
        }

        return (nil, false)
    }
}

// MARK: - Controller

@MainActor
final class FocusToolsController: ObservableObject {
    static let enabledKey = "widgetFocusToolsEnabled"
    static let collapsedBarKey = "widgetPomodoroCollapsedBar"
    static let soundKey = "widgetPomodoroSound"
    static let customFocusMinutesKey = "widgetPomodoroFocusMinutes"
    static let customBreakMinutesKey = "widgetPomodoroBreakMinutes"
    static let noteKey = "widgetQuickNoteText"

    @Published var isEnabled: Bool {
        didSet {
            guard isEnabled != oldValue else { return }
            if !isDemo {
                defaults.set(isEnabled, forKey: Self.enabledKey)
            }
            if !isEnabled, isRunning {
                pauseTimerInternally()
            }
            onChange?()
        }
    }

    @Published var showsTimerInCollapsedBar: Bool {
        didSet {
            guard showsTimerInCollapsedBar != oldValue else { return }
            if !isDemo {
                defaults.set(showsTimerInCollapsedBar, forKey: Self.collapsedBarKey)
            }
            onChange?()
        }
    }

    @Published var playsCompletionSound: Bool {
        didSet {
            guard playsCompletionSound != oldValue else { return }
            if !isDemo {
                defaults.set(playsCompletionSound, forKey: Self.soundKey)
            }
        }
    }

    @Published var customFocusMinutes: Int {
        didSet {
            let clamped = min(90, max(5, customFocusMinutes))
            if customFocusMinutes != clamped {
                customFocusMinutes = clamped
            }
            guard customFocusMinutes != oldValue else { return }
            if !isDemo {
                defaults.set(customFocusMinutes, forKey: Self.customFocusMinutesKey)
            }
            if !isRunning, selectedPreset == .focus25 {
                remainingSeconds = durationSeconds(for: .focus25)
                onChange?()
            }
        }
    }

    @Published var customBreakMinutes: Int {
        didSet {
            let clamped = min(30, max(1, customBreakMinutes))
            if customBreakMinutes != clamped {
                customBreakMinutes = clamped
            }
            guard customBreakMinutes != oldValue else { return }
            if !isDemo {
                defaults.set(customBreakMinutes, forKey: Self.customBreakMinutesKey)
            }
            if !isRunning, selectedPreset == .shortBreak {
                remainingSeconds = durationSeconds(for: .shortBreak)
                onChange?()
            }
        }
    }

    @Published var selectedPreset: PomodoroPreset = .focus25
    @Published private(set) var remainingSeconds: Int = 25 * 60
    @Published private(set) var isRunning: Bool = false
    @Published private(set) var completedSessions: Int = 0

    @Published var quickNote: String {
        didSet {
            guard quickNote != oldValue else { return }
            if !isDemo {
                defaults.set(quickNote, forKey: Self.noteKey)
            }
        }
    }

    @Published private(set) var stats = SystemStatsSnapshot(
        cpuPercent: 0,
        memoryPercent: 0,
        memoryUsedGB: 0,
        memoryTotalGB: 0,
        batteryPercent: nil,
        isCharging: false
    )

    var onChange: (() -> Void)?
    var onSessionCompleted: ((Bool) -> Void)?

    private let defaults: UserDefaults
    private let isDemo: Bool
    private let sampler = SystemStatsSampler()
    private var monitorTask: Task<Void, Never>?
    private var countdownTask: Task<Void, Never>?
    private var targetEndDate: Date?

    func durationSeconds(for preset: PomodoroPreset) -> Int {
        switch preset {
        case .focus25: customFocusMinutes * 60
        case .focus15: 15 * 60
        case .shortBreak: customBreakMinutes * 60
        case .longBreak: 15 * 60
        }
    }

    func pillLabel(for preset: PomodoroPreset) -> String {
        switch preset {
        case .focus25: "\(customFocusMinutes)m"
        case .shortBreak: "\(customBreakMinutes)m"
        case .focus15, .longBreak: preset.pillLabel
        }
    }

    var progress: Double {
        let total = Double(max(1, durationSeconds(for: selectedPreset)))
        let elapsed = total - Double(max(0, remainingSeconds))
        return min(1, max(0, elapsed / total))
    }

    var formattedRemaining: String {
        let clamped = max(0, remainingSeconds)
        let minutes = clamped / 60
        let seconds = clamped % 60
        return String(format: "%02d:%02d", minutes, seconds)
    }

    var shouldShowTimerInCollapsedBar: Bool {
        isEnabled && showsTimerInCollapsedBar && isRunning
    }

    init(defaults: UserDefaults = .standard, demo: Bool = false) {
        self.defaults = defaults
        self.isDemo = demo

        if demo {
            self.isEnabled = true
            self.showsTimerInCollapsedBar = true
            self.playsCompletionSound = true
            self.customFocusMinutes = 25
            self.customBreakMinutes = 5
            self.quickNote = L10n.language == .simplifiedChinese
                ? "1. 完成 Pacer 灵动岛动效\n2. 整理今日代码评审要点"
                : "1. Polish Dynamic Island motion\n2. Wrap up PR review notes"
            self.completedSessions = 2
            self.stats = SystemStatsSnapshot(
                cpuPercent: 26,
                memoryPercent: 58,
                memoryUsedGB: 9.3,
                memoryTotalGB: 16.0,
                batteryPercent: 88,
                isCharging: true
            )
        } else {
            self.isEnabled = defaults.object(forKey: Self.enabledKey) as? Bool ?? true
            self.showsTimerInCollapsedBar = defaults.object(forKey: Self.collapsedBarKey) as? Bool ?? true
            self.playsCompletionSound = defaults.object(forKey: Self.soundKey) as? Bool ?? true
            let savedFocus = defaults.object(forKey: Self.customFocusMinutesKey) as? Int ?? 25
            self.customFocusMinutes = min(90, max(5, savedFocus))
            let savedBreak = defaults.object(forKey: Self.customBreakMinutesKey) as? Int ?? 5
            self.customBreakMinutes = min(30, max(1, savedBreak))
            self.quickNote = defaults.string(forKey: Self.noteKey) ?? ""
        }
        self.remainingSeconds = durationSeconds(for: selectedPreset)
    }

    func startMonitoring() {
        guard !isDemo, monitorTask == nil else { return }
        let sampler = self.sampler
        monitorTask = Task { [weak self] in
            var firstSample = true
            while !Task.isCancelled {
                let snapshot = await sampler.sample(withInitialDelta: firstSample)
                firstSample = false
                guard !Task.isCancelled, let self else { break }
                if self.stats != snapshot {
                    self.stats = snapshot
                }
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
        if isRunning {
            pauseTimerInternally()
            onChange?()
        } else {
            countdownTask?.cancel()
            countdownTask = nil
            targetEndDate = nil
        }
    }

    func selectPreset(_ preset: PomodoroPreset) {
        pauseTimerInternally()
        selectedPreset = preset
        remainingSeconds = durationSeconds(for: preset)
        onChange?()
    }

    func toggleTimer() {
        if isRunning {
            pauseTimerInternally()
            onChange?()
        } else {
            startTimerInternally()
            onChange?()
        }
    }

    func resetTimer() {
        pauseTimerInternally()
        remainingSeconds = durationSeconds(for: selectedPreset)
        onChange?()
    }

    func copyQuickNoteToPasteboard() {
        guard !quickNote.isEmpty else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(quickNote, forType: .string)
    }

    func clearQuickNote() {
        guard !quickNote.isEmpty else { return }
        quickNote = ""
    }

    private func startTimerInternally() {
        countdownTask?.cancel()
        if remainingSeconds <= 0 {
            remainingSeconds = durationSeconds(for: selectedPreset)
        }
        isRunning = true
        let endDate = Date().addingTimeInterval(TimeInterval(remainingSeconds))
        targetEndDate = endDate

        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let self, self.isRunning else { break }
                let remaining = Int(ceil(endDate.timeIntervalSinceNow))
                if remaining <= 0 {
                    self.completeCurrentSession()
                    break
                } else if remaining != self.remainingSeconds {
                    self.remainingSeconds = remaining
                }
            }
        }
    }

    private func pauseTimerInternally() {
        countdownTask?.cancel()
        countdownTask = nil
        if let endDate = targetEndDate, isRunning {
            remainingSeconds = max(0, Int(ceil(endDate.timeIntervalSinceNow)))
        }
        targetEndDate = nil
        isRunning = false
    }

    private func completeCurrentSession() {
        countdownTask?.cancel()
        countdownTask = nil
        targetEndDate = nil
        isRunning = false
        let wasBreak = selectedPreset.isBreak
        completedSessions += 1
        if playsCompletionSound {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }
        remainingSeconds = durationSeconds(for: selectedPreset)
        onChange?()
        onSessionCompleted?(wasBreak)
    }
}

// MARK: - Theme Tokens

private enum FocusTheme {
    static var isZH: Bool { L10n.language == .simplifiedChinese }

    static func primaryAccent(isBreak: Bool) -> Color {
        if isBreak {
            return PacerPalette.light
                ? Color(red: 0.08, green: 0.56, blue: 0.39)
                : Color(red: 0.24, green: 0.87, blue: 0.62)
        }
        return PacerPalette.light
            ? Color(red: 0.86, green: 0.31, blue: 0.14)
            : Color(red: 1.0, green: 0.45, blue: 0.28)
    }

    static func secondaryAccent(isBreak: Bool) -> Color {
        if isBreak {
            return PacerPalette.light
                ? Color(red: 0.05, green: 0.52, blue: 0.56)
                : Color(red: 0.20, green: 0.78, blue: 0.84)
        }
        return PacerPalette.light
            ? Color(red: 0.90, green: 0.48, blue: 0.08)
            : Color(red: 1.0, green: 0.65, blue: 0.24)
    }

    static func ringGradient(isBreak: Bool) -> LinearGradient {
        LinearGradient(
            colors: [primaryAccent(isBreak: isBreak), secondaryAccent(isBreak: isBreak)],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    static func cpuGradient() -> LinearGradient {
        let colors: [Color] = PacerPalette.light
            ? [Color(red: 0.04, green: 0.56, blue: 0.84), Color(red: 0.14, green: 0.40, blue: 0.90)]
            : [Color(red: 0.24, green: 0.84, blue: 0.98), Color(red: 0.28, green: 0.56, blue: 1.0)]
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    static func memoryGradient() -> LinearGradient {
        let colors: [Color] = PacerPalette.light
            ? [Color(red: 0.48, green: 0.32, blue: 0.86), Color(red: 0.34, green: 0.26, blue: 0.78)]
            : [Color(red: 0.72, green: 0.54, blue: 1.0), Color(red: 0.46, green: 0.44, blue: 0.98)]
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    static func batteryGradient(percent: Int?) -> LinearGradient {
        let isLow = percent.map { $0 < 20 } ?? false
        let colors: [Color]
        if isLow {
            colors = PacerPalette.light
                ? [Color(red: 0.86, green: 0.52, blue: 0.06), Color(red: 0.80, green: 0.38, blue: 0.08)]
                : [Color(red: 1.0, green: 0.72, blue: 0.24), Color(red: 1.0, green: 0.52, blue: 0.18)]
        } else {
            colors = PacerPalette.light
                ? [Color(red: 0.08, green: 0.58, blue: 0.38), Color(red: 0.05, green: 0.50, blue: 0.46)]
                : [Color(red: 0.24, green: 0.88, blue: 0.56), Color(red: 0.18, green: 0.76, blue: 0.68)]
        }
        return LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing)
    }

    static func cpuTint(percent: Double) -> Color {
        if percent >= 90 { return PacerPalette.danger }
        if percent >= 75 { return PacerPalette.attention }
        return PacerPalette.light
            ? Color(red: 0.05, green: 0.45, blue: 0.78)
            : Color(red: 0.34, green: 0.78, blue: 1.0)
    }

    static func memoryTint(percent: Double) -> Color {
        if percent >= 92 { return PacerPalette.danger }
        if percent >= 80 { return PacerPalette.attention }
        return PacerPalette.light
            ? Color(red: 0.44, green: 0.28, blue: 0.78)
            : Color(red: 0.69, green: 0.56, blue: 1.0)
    }

    static func batteryTint(percent: Int?, isCharging: Bool) -> Color {
        guard let percent else {
            return PacerPalette.light
                ? Color(red: 0.10, green: 0.54, blue: 0.36)
                : Color(red: 0.34, green: 0.84, blue: 0.56)
        }
        if !isCharging && percent <= 15 { return PacerPalette.danger }
        if !isCharging && percent <= 25 { return PacerPalette.attention }
        return PacerPalette.light
            ? Color(red: 0.10, green: 0.56, blue: 0.30)
            : Color(red: 0.32, green: 0.86, blue: 0.52)
    }

    static func batterySymbol(percent: Int?) -> String {
        guard let percent else { return "powerplug.fill" }
        switch percent {
        case 88...100: return "battery.100"
        case 63..<88: return "battery.75"
        case 38..<63: return "battery.50"
        case 13..<38: return "battery.25"
        default: return "battery.0"
        }
    }

    static var cardBorder: Color {
        PacerPalette.overlay(PacerPalette.light ? 0.11 : 0.09)
    }
}

// MARK: - Compact Collapsed Bar Badge

struct CompactPomodoroBadge: View {
    @ObservedObject var tools: FocusToolsController
    var fontSize: CGFloat = 11.5

    var body: some View {
        if tools.shouldShowTimerInCollapsedBar {
            let accent = FocusTheme.primaryAccent(isBreak: tools.selectedPreset.isBreak)
            HStack(spacing: 4) {
                Image(systemName: tools.selectedPreset.symbol)
                    .font(.system(size: max(9.5, fontSize - 1), weight: .semibold))
                    .foregroundStyle(accent)
                    .shadow(
                        color: accent.opacity(PacerPalette.light ? 0.22 : 0.65),
                        radius: 3.5
                    )

                Text(tools.formattedRemaining)
                    .font(.system(size: fontSize, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.primary)
            }
            .padding(.horizontal, 6.5)
            .padding(.vertical, 2.5)
            .background(
                Capsule()
                    .fill(accent.opacity(PacerPalette.light ? 0.12 : 0.16))
            )
            .overlay(
                Capsule()
                    .strokeBorder(accent.opacity(PacerPalette.light ? 0.26 : 0.34), lineWidth: 0.75)
            )
            .fixedSize()
        }
    }
}

// MARK: - Overview Tile (76pt)

struct FocusToolsOverviewTile: View {
    @ObservedObject var tools: FocusToolsController
    let openDetail: () -> Void

    @State private var tileHovered = false
    @State private var playHovered = false

    var body: some View {
        let isBreak = tools.selectedPreset.isBreak
        let accent = FocusTheme.primaryAccent(isBreak: isBreak)

        HStack(spacing: 10) {
            Button(action: openDetail) {
                Group {
                    if tools.isRunning {
                        runningContent(accent: accent, isBreak: isBreak)
                    } else {
                        idleContent(accent: accent)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button(action: { tools.toggleTimer() }) {
                Image(systemName: tools.isRunning ? "pause.fill" : "play.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundStyle(tools.isRunning ? .white : accent)
                    .frame(width: 32, height: 32)
                    .background(
                        Circle().fill(
                            tools.isRunning
                                ? AnyShapeStyle(FocusTheme.ringGradient(isBreak: isBreak))
                                : AnyShapeStyle(accent.opacity(playHovered ? 0.24 : 0.15))
                        )
                    )
                    .overlay(
                        Circle().strokeBorder(
                            accent.opacity(tools.isRunning ? 0.4 : 0.28),
                            lineWidth: 0.75
                        )
                    )
                    .shadow(
                        color: tools.isRunning ? accent.opacity(PacerPalette.light ? 0.2 : 0.42) : .clear,
                        radius: 4
                    )
            }
            .buttonStyle(.plain)
            .onHover { playHovered = $0 }
            .help(
                tools.isRunning
                    ? (FocusTheme.isZH ? "暂停番茄钟" : "Pause Pomodoro")
                    : (FocusTheme.isZH ? "开始番茄钟" : "Start Pomodoro")
            )
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 9)
        .frame(maxWidth: .infinity, minHeight: 76, maxHeight: 76)
        .background(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(tileHovered ? PacerPalette.hover : PacerPalette.fill)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(
                    tools.isRunning
                        ? accent.opacity(PacerPalette.light ? 0.28 : 0.34)
                        : FocusTheme.cardBorder,
                    lineWidth: 0.85
                )
        )
        .onHover { tileHovered = $0 }
    }

    private func runningContent(accent: Color, isBreak: Bool) -> some View {
        HStack(spacing: 10) {
            ZStack {
                Circle()
                    .stroke(PacerPalette.track, lineWidth: 3.5)
                Circle()
                    .trim(from: 0, to: max(0.03, tools.progress))
                    .stroke(
                        FocusTheme.ringGradient(isBreak: isBreak),
                        style: StrokeStyle(lineWidth: 3.5, lineCap: .round)
                    )
                    .rotationEffect(.degrees(-90))
                    .animation(.easeInOut(duration: 0.35), value: tools.progress)

                Image(systemName: tools.selectedPreset.symbol)
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(accent)
            }
            .frame(width: 36, height: 36)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 5) {
                    Text(tools.selectedPreset.activePhaseLabel)
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(accent)

                    Text(tools.pillLabel(for: tools.selectedPreset))
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1)
                        .background(PacerPalette.overlay(0.06), in: Capsule())

                    if tools.completedSessions > 0 {
                        Text("×\(tools.completedSessions)")
                            .font(.system(size: 9.5, weight: .semibold))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.secondary)
                    }
                }

                Text(tools.formattedRemaining)
                    .font(.system(size: 20, weight: .bold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)

                HStack(spacing: 8) {
                    Text("CPU \(Int(tools.stats.cpuPercent.rounded()))%")
                    Text("RAM \(Int(tools.stats.memoryPercent.rounded()))%")
                }
                .font(.system(size: 9.5, weight: .medium))
                .monospacedDigit()
                .foregroundStyle(PacerPalette.tertiary)
            }
        }
    }

    private func idleContent(accent: Color) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Image(systemName: "timer")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(accent)

                Text(FocusTheme.isZH ? "专注与系统" : "Focus & System")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)

                Text(tools.formattedRemaining)
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.secondary)
                    .padding(.horizontal, 5.5)
                    .padding(.vertical, 1.5)
                    .background(PacerPalette.overlay(0.06), in: Capsule())

                Spacer(minLength: 4)

                if let battery = tools.stats.batteryPercent {
                    HStack(spacing: 2.5) {
                        if tools.stats.isCharging {
                            Image(systemName: "bolt.fill")
                                .font(.system(size: 8.5, weight: .bold))
                                .foregroundStyle(FocusTheme.batteryTint(percent: battery, isCharging: true))
                        }
                        Text("\(battery)%")
                            .font(.system(size: 10, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.secondary)
                    }
                }
            }

            HStack(spacing: 10) {
                miniMetricBar(
                    label: "CPU",
                    percent: tools.stats.cpuPercent,
                    tint: FocusTheme.cpuTint(percent: tools.stats.cpuPercent)
                )
                miniMetricBar(
                    label: "RAM",
                    percent: tools.stats.memoryPercent,
                    tint: FocusTheme.memoryTint(percent: tools.stats.memoryPercent)
                )
            }
        }
    }

    private func miniMetricBar(label: String, percent: Double, tint: Color) -> some View {
        let ratio = min(1, max(0, percent / 100))
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 4) {
                Text(label)
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(PacerPalette.tertiary)
                Spacer(minLength: 2)
                Text("\(Int(percent.rounded()))%")
                    .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                    .monospacedDigit()
                    .foregroundStyle(PacerPalette.primary)
            }
            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(PacerPalette.track)
                    Capsule()
                        .fill(tint)
                        .frame(width: max(ratio > 0 ? 4 : 0, geo.size.width * ratio))
                        .animation(.easeOut(duration: 0.35), value: ratio)
                }
            }
            .frame(height: 4.5)
        }
    }
}

// MARK: - Detail View (Borderless 3-Zone Panoramic NookX Layout, 720×168)

struct FocusToolsDetailView: View {
    @ObservedObject var tools: FocusToolsController
    var onFocusText: () -> Void = {}
    var onEditingChanged: (Bool) -> Void = { _ in }

    @FocusState private var isNoteFocused: Bool
    @State private var copyToken = 0
    @State private var copiedRecently = false
    @State private var hoveredPreset: PomodoroPreset?
    @State private var playHovered = false
    @State private var resetHovered = false
    @State private var copyHovered = false
    @State private var clearHovered = false

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            pomodoroZone
                .frame(width: 224)
                .frame(maxHeight: .infinity)

            verticalHairline

            systemHealthZone
                .frame(width: 176)
                .frame(maxHeight: .infinity)

            verticalHairline

            scratchpadZone
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(height: 168)
        .padding(.horizontal, 8)
        .padding(.horizontal, IslandMetrics.rowInset)
        .onChange(of: isNoteFocused) { _, focused in
            onEditingChanged(focused)
            if focused {
                onFocusText()
            }
        }
        .onDisappear {
            if isNoteFocused {
                isNoteFocused = false
                onEditingChanged(false)
            }
        }
        .task(id: copyToken) {
            guard copyToken > 0 else { return }
            copiedRecently = true
            try? await Task.sleep(for: .milliseconds(1200))
            if !Task.isCancelled {
                copiedRecently = false
            }
        }
    }

    private var verticalHairline: some View {
        let midOpacity: Double = PacerPalette.light ? 0.14 : 0.16
        return Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        PacerPalette.overlay(0),
                        PacerPalette.overlay(midOpacity),
                        PacerPalette.overlay(midOpacity),
                        PacerPalette.overlay(0)
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1)
            .padding(.vertical, 10)
            .accessibilityHidden(true)
    }

    // MARK: Zone 1 (Left, ~224pt) — Radiant Pomodoro Focus Timer

    private var pomodoroZone: some View {
        let isBreak = tools.selectedPreset.isBreak
        let accent = FocusTheme.primaryAccent(isBreak: isBreak)
        let secondary = FocusTheme.secondaryAccent(isBreak: isBreak)
        let ringProgress = tools.isRunning ? max(0.02, tools.progress) : tools.progress
        let canReset = tools.isRunning || tools.remainingSeconds != tools.durationSeconds(for: tools.selectedPreset)
        let glowPeak = tools.isRunning
            ? (PacerPalette.light ? 0.22 : 0.30)
            : (PacerPalette.light ? 0.12 : 0.16)
        let glowMid = tools.isRunning
            ? (PacerPalette.light ? 0.09 : 0.14)
            : (PacerPalette.light ? 0.04 : 0.07)

        return HStack(alignment: .center, spacing: 14) {
            // 86×86 animated gradient ring with ambient radial glow
            ZStack {
                Circle()
                    .stroke(PacerPalette.track, lineWidth: 7)

                Circle()
                    .stroke(accent.opacity(PacerPalette.light ? 0.08 : 0.12), lineWidth: 7)

                if ringProgress > 0 {
                    Circle()
                        .trim(from: 0, to: ringProgress)
                        .stroke(
                            FocusTheme.ringGradient(isBreak: isBreak),
                            style: StrokeStyle(lineWidth: 7, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .shadow(
                            color: accent.opacity(PacerPalette.light ? 0.22 : (tools.isRunning ? 0.48 : 0.24)),
                            radius: tools.isRunning ? 6 : 3
                        )
                        .animation(.easeInOut(duration: 0.35), value: ringProgress)
                }

                VStack(spacing: 1) {
                    Text(tools.formattedRemaining)
                        .font(.system(size: 22, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PacerPalette.primary)
                        .minimumScaleFactor(0.8)
                        .lineLimit(1)

                    Text(
                        tools.isRunning
                            ? tools.selectedPreset.activePhaseLabel
                            : (isBreak
                                ? (FocusTheme.isZH ? "休息" : "Break")
                                : (FocusTheme.isZH ? "专注" : "Focus"))
                    )
                    .font(.system(size: 9.5, weight: .semibold))
                    .foregroundStyle(tools.isRunning ? accent : PacerPalette.tertiary)
                    .lineLimit(1)
                }
                .padding(.horizontal, 10)
            }
            .frame(width: 86, height: 86)
            .background {
                RadialGradient(
                    colors: [
                        accent.opacity(glowPeak),
                        secondary.opacity(glowMid),
                        .clear
                    ],
                    center: .center,
                    startRadius: 8,
                    endRadius: 62
                )
                .frame(width: 126, height: 126)
                .allowsHitTesting(false)
            }

            // Right control stack: 2×2 preset grid + circular Start/Pause, Reset & session count
            VStack(alignment: .leading, spacing: 11) {
                VStack(spacing: 5) {
                    HStack(spacing: 5) {
                        presetChip(.focus25)
                        presetChip(.focus15)
                    }
                    HStack(spacing: 5) {
                        presetChip(.shortBreak)
                        presetChip(.longBreak)
                    }
                }

                HStack(spacing: 7) {
                    Button {
                        tools.toggleTimer()
                    } label: {
                        Image(systemName: tools.isRunning ? "pause.fill" : "play.fill")
                            .font(.system(size: 11, weight: .bold))
                            .foregroundStyle(tools.isRunning ? .white : accent)
                            .frame(width: 28, height: 28)
                            .background(
                                Circle().fill(
                                    tools.isRunning
                                        ? AnyShapeStyle(FocusTheme.ringGradient(isBreak: isBreak))
                                        : AnyShapeStyle(accent.opacity(playHovered ? 0.26 : 0.16))
                                )
                            )
                            .overlay(
                                Circle().strokeBorder(
                                    accent.opacity(tools.isRunning ? 0.45 : 0.32),
                                    lineWidth: 0.85
                                )
                            )
                            .shadow(
                                color: tools.isRunning
                                    ? accent.opacity(PacerPalette.light ? 0.22 : 0.42)
                                    : .clear,
                                radius: 5,
                                y: 1
                            )
                    }
                    .buttonStyle(.plain)
                    .onHover { playHovered = $0 }
                    .help(
                        tools.isRunning
                            ? (FocusTheme.isZH ? "暂停番茄钟" : "Pause Pomodoro")
                            : (FocusTheme.isZH ? "开始番茄钟" : "Start Pomodoro")
                    )

                    Button {
                        tools.resetTimer()
                    } label: {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(canReset ? PacerPalette.primary : PacerPalette.tertiary)
                            .frame(width: 24, height: 24)
                            .background(
                                Circle().fill(
                                    PacerPalette.overlay(
                                        canReset
                                            ? (resetHovered ? 0.12 : 0.07)
                                            : 0.03
                                    )
                                )
                            )
                            .overlay(
                                Circle().strokeBorder(
                                    PacerPalette.overlay(canReset ? 0.12 : 0.06),
                                    lineWidth: 0.75
                                )
                            )
                    }
                    .buttonStyle(.plain)
                    .disabled(!canReset)
                    .onHover { resetHovered = $0 }
                    .help(FocusTheme.isZH ? "重置计时" : "Reset Timer")

                    Spacer(minLength: 2)

                    HStack(spacing: 2.5) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 10, weight: .semibold))
                            .foregroundStyle(
                                tools.completedSessions > 0
                                    ? FocusTheme.primaryAccent(isBreak: true)
                                    : PacerPalette.tertiary
                            )
                        Text("×\(tools.completedSessions)")
                            .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(
                                tools.completedSessions > 0
                                    ? PacerPalette.secondary
                                    : PacerPalette.tertiary
                            )
                    }
                    .opacity(tools.completedSessions > 0 ? 1 : 0.7)
                    .help(FocusTheme.isZH ? "已完成番茄数" : "Completed Sessions")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func presetChip(_ preset: PomodoroPreset) -> some View {
        let selected = tools.selectedPreset == preset
        let hovered = hoveredPreset == preset
        let presetAccent = FocusTheme.primaryAccent(isBreak: preset.isBreak)

        return Button {
            tools.selectPreset(preset)
        } label: {
            Text(tools.pillLabel(for: preset))
                .font(.system(size: 10.5, weight: selected ? .semibold : .medium))
                .foregroundStyle(selected ? PacerPalette.primary : PacerPalette.secondary)
                .frame(maxWidth: .infinity)
                .frame(height: 22)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(
                            selected
                                ? presetAccent.opacity(PacerPalette.light ? 0.16 : 0.25)
                                : PacerPalette.overlay(hovered ? 0.09 : 0.05)
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .strokeBorder(
                            selected
                                ? presetAccent.opacity(PacerPalette.light ? 0.42 : 0.48)
                                : PacerPalette.overlay(0.06),
                            lineWidth: 0.75
                        )
                )
        }
        .buttonStyle(.plain)
        .onHover { inside in
            hoveredPreset = inside ? preset : (hoveredPreset == preset ? nil : hoveredPreset)
        }
    }

    // MARK: Zone 2 (Center, ~176pt) — Sleek Nook X Live System Health Monitor

    private var systemHealthZone: some View {
        let pct = tools.stats.batteryPercent
        let isLowBattery = pct.map { $0 < 20 } ?? false
        let batteryTint: Color = isLowBattery
            ? PacerPalette.attention
            : (PacerPalette.light
                ? Color(red: 0.08, green: 0.58, blue: 0.38)
                : Color(red: 0.24, green: 0.88, blue: 0.56))
        let batteryReading = pct.map { "\($0)%" } ?? (FocusTheme.isZH ? "电源供电" : "AC")
        let batteryRatio = pct.map { Double($0) / 100 } ?? 1.0

        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 5) {
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(PacerPalette.tertiary)

                Text(FocusTheme.isZH ? "系统状态" : "System")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PacerPalette.secondary)
            }

            VStack(alignment: .leading, spacing: 11) {
                telemetryRow(
                    symbol: "cpu",
                    symbolColor: PacerPalette.light
                        ? Color(red: 0.04, green: 0.52, blue: 0.84)
                        : Color(red: 0.28, green: 0.82, blue: 1.0),
                    label: "CPU",
                    reading: "\(Int(tools.stats.cpuPercent.rounded()))%",
                    ratio: tools.stats.cpuPercent / 100,
                    gradient: FocusTheme.cpuGradient(),
                    showBolt: false
                )

                telemetryRow(
                    symbol: "memorychip",
                    symbolColor: PacerPalette.light
                        ? Color(red: 0.46, green: 0.30, blue: 0.84)
                        : Color(red: 0.70, green: 0.54, blue: 1.0),
                    label: FocusTheme.isZH ? "内存" : "Memory",
                    reading: memoryReading,
                    ratio: tools.stats.memoryPercent / 100,
                    gradient: FocusTheme.memoryGradient(),
                    showBolt: false
                )

                telemetryRow(
                    symbol: FocusTheme.batterySymbol(percent: pct),
                    symbolColor: batteryTint,
                    label: FocusTheme.isZH ? "电池" : "Battery",
                    reading: batteryReading,
                    ratio: batteryRatio,
                    gradient: FocusTheme.batteryGradient(percent: pct),
                    showBolt: pct != nil && tools.stats.isCharging
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var memoryReading: String {
        guard tools.stats.memoryTotalGB > 0 else { return "—" }
        return String(format: "%.1f / %.0fG", tools.stats.memoryUsedGB, tools.stats.memoryTotalGB)
    }

    private func telemetryRow(
        symbol: String,
        symbolColor: Color,
        label: String,
        reading: String,
        ratio: Double,
        gradient: LinearGradient,
        showBolt: Bool
    ) -> some View {
        let clamped = min(1, max(0, ratio))
        return VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 10.5, weight: .semibold))
                    .foregroundStyle(symbolColor)
                    .frame(width: 13, alignment: .center)

                Text(label)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)

                Spacer(minLength: 4)

                if showBolt {
                    Image(systemName: "bolt.fill")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(symbolColor)
                }

                Text(reading)
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .foregroundStyle(PacerPalette.primary)
                    .lineLimit(1)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(PacerPalette.track)
                    Capsule()
                        .fill(gradient)
                        .frame(width: max(clamped > 0 ? 4 : 0, geo.size.width * clamped))
                        .animation(.easeOut(duration: 0.35), value: clamped)
                }
            }
            .frame(height: 4)
        }
    }

    // MARK: Zone 3 (Right, flexible ~252pt) — Minimalist Quick Scratchpad

    private var scratchpadZone: some View {
        let hasText = !tools.quickNote.isEmpty
        let focusRing = FocusTheme.primaryAccent(isBreak: tools.selectedPreset.isBreak)
        let copyTint = copiedRecently
            ? FocusTheme.primaryAccent(isBreak: true)
            : (hasText ? PacerPalette.secondary : PacerPalette.tertiary)

        return VStack(alignment: .leading, spacing: 7) {
            HStack(spacing: 5) {
                Image(systemName: "note.text")
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundStyle(PacerPalette.tertiary)

                Text(FocusTheme.isZH ? "速记便签" : "Scratchpad")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(PacerPalette.secondary)

                Spacer(minLength: 4)

                Button {
                    tools.copyQuickNoteToPasteboard()
                    copyToken += 1
                } label: {
                    Image(systemName: copiedRecently ? "checkmark" : "doc.on.doc")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(copyTint)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(
                                    copiedRecently
                                        ? FocusTheme.primaryAccent(isBreak: true).opacity(PacerPalette.light ? 0.12 : 0.18)
                                        : PacerPalette.overlay(hasText && copyHovered ? 0.09 : 0.04)
                                )
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasText)
                .onHover { copyHovered = $0 }
                .help(FocusTheme.isZH ? "复制全部内容" : "Copy All")

                Button {
                    tools.clearQuickNote()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(hasText ? PacerPalette.secondary : PacerPalette.tertiary)
                        .frame(width: 22, height: 22)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(PacerPalette.overlay(hasText && clearHovered ? 0.09 : 0.04))
                        )
                }
                .buttonStyle(.plain)
                .disabled(!hasText)
                .onHover { clearHovered = $0 }
                .help(FocusTheme.isZH ? "清空便签" : "Clear Scratchpad")
            }

            ZStack(alignment: .topLeading) {
                TextEditor(text: $tools.quickNote)
                    .scrollContentBackground(.hidden)
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(PacerPalette.primary)
                    .focused($isNoteFocused)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 5)
                    .simultaneousGesture(
                        TapGesture().onEnded {
                            onFocusText()
                            isNoteFocused = true
                        }
                    )

                if tools.quickNote.isEmpty {
                    Text(
                        FocusTheme.isZH
                            ? "随手记录灵感、待办或临时片段…"
                            : "Jot down quick notes, tasks, or snippets…"
                    )
                    .font(.system(size: 11.5, weight: .regular))
                    .foregroundStyle(PacerPalette.tertiary)
                    .padding(.horizontal, 11)
                    .padding(.vertical, 6)
                    .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(
                        PacerPalette.overlay(
                            isNoteFocused
                                ? (PacerPalette.light ? 0.05 : 0.06)
                                : (PacerPalette.light ? 0.035 : 0.04)
                        )
                    )
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .strokeBorder(
                        isNoteFocused
                            ? focusRing.opacity(PacerPalette.light ? 0.45 : 0.55)
                            : PacerPalette.overlay(PacerPalette.light ? 0.08 : 0.07),
                        lineWidth: isNoteFocused ? 1 : 0.75
                    )
            )
        }
        .padding(.vertical, 6)
    }
}
