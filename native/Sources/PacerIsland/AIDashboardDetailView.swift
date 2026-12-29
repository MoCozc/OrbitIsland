import AppKit
import PacerCore
import SwiftUI

// MARK: - AI Command Center Palette

@MainActor
private enum AIDashboardPalette {
    static var isLight: Bool { PacerPalette.light }
    static var isZH: Bool { L10n.language == .simplifiedChinese }

    static var cyanAccent: Color {
        isLight
            ? Color(red: 0.04, green: 0.50, blue: 0.78)
            : Color(red: 0.35, green: 0.84, blue: 1.0)
    }

    static var indigoGlow: Color {
        isLight
            ? Color(red: 0.32, green: 0.34, blue: 0.84)
            : Color(red: 0.42, green: 0.46, blue: 0.98)
    }
}

// MARK: - Panoramic AI Command Center (720pt × ~176pt)

struct AIDashboardDetailView: View {
    @ObservedObject var model: IslandModel

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ZStack {
            ambientGlow

            HStack(alignment: .top, spacing: 10) {
                tasksCommandZone
                    .frame(width: 368, alignment: .topLeading)

                panoramicDivider

                quotaRingsZone
                    .frame(minWidth: 260, maxWidth: .infinity, alignment: .topLeading)
            }
            .padding(.horizontal, IslandMetrics.rowInset)
            .padding(.vertical, 4)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .environment(\.showsCodexResets, true)
    }

    // MARK: Ambient Radial Glow

    private var ambientGlow: some View {
        let isLight = AIDashboardPalette.isLight
        return ZStack {
            RadialGradient(
                colors: [
                    AIDashboardPalette.cyanAccent.opacity(isLight ? 0.055 : 0.085),
                    AIDashboardPalette.cyanAccent.opacity(isLight ? 0.015 : 0.025),
                    .clear
                ],
                center: UnitPoint(x: 0.20, y: 0.12),
                startRadius: 8,
                endRadius: 270
            )

            RadialGradient(
                colors: [
                    AIDashboardPalette.indigoGlow.opacity(isLight ? 0.045 : 0.075),
                    AIDashboardPalette.indigoGlow.opacity(isLight ? 0.012 : 0.020),
                    .clear
                ],
                center: UnitPoint(x: 0.82, y: 0.18),
                startRadius: 10,
                endRadius: 250
            )
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    // MARK: Vertical Hairline Divider

    private var panoramicDivider: some View {
        LinearGradient(
            colors: [.clear, PacerPalette.hairline, PacerPalette.hairline, .clear],
            startPoint: .top,
            endPoint: .bottom
        )
        .frame(width: 1, height: 152)
        .padding(.top, 8)
        .accessibilityHidden(true)
    }

    // MARK: Zone 1 (Left, 368pt) — Live AI Tasks Command List

    private var tasksCommandZone: some View {
        let rows = model.taskPresentation.rows
        let hasError = model.navigationError != nil
        let scrollHeight: CGFloat = hasError ? 120 : 138

        return VStack(alignment: .leading, spacing: 6) {
            tasksHeader

            if rows.isEmpty {
                emptyTasksState
                    .frame(maxWidth: .infinity)
                    .frame(height: scrollHeight)
            } else {
                ScrollView(.vertical) {
                    LazyVStack(alignment: .leading, spacing: 2.5) {
                        ForEach(rows, id: \.activity.id) { row in
                            PanoramicTaskRow(
                                row: row,
                                canOpen: model.canOpen(row.activity),
                                reduceMotion: reduceMotion
                            ) {
                                model.open(row.activity)
                            }
                        }
                    }
                    .padding(.vertical, 1)
                    .background(CompactScrollbarStyle())
                }
                .scrollIndicators(.automatic)
                .frame(height: scrollHeight)
            }

            if let error = model.navigationError {
                HStack(spacing: 5) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 9.5, weight: .semibold))
                    Text(error)
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .truncationMode(.tail)
                }
                .foregroundStyle(PacerPalette.attention)
                .frame(height: 14, alignment: .leading)
                .padding(.horizontal, 4)
            }
        }
    }

    private var tasksHeader: some View {
        let runningCount = model.running.count
        let isRunning = runningCount > 0
        let isZH = AIDashboardPalette.isZH
        let cyan = AIDashboardPalette.cyanAccent

        return HStack(spacing: 6) {
            Text(isZH ? "AI 任务" : "AI Tasks")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(PacerPalette.secondary)
                .lineLimit(1)

            // Live status pill
            HStack(spacing: 4) {
                if isRunning {
                    LiveStatusPulseDot(tint: cyan, diameter: 4.5, animates: !reduceMotion)
                } else {
                    Circle()
                        .fill(PacerPalette.overlay(0.28))
                        .frame(width: 4.5, height: 4.5)
                }

                Text(
                    isRunning
                        ? (isZH ? "\(runningCount) 运行中" : "\(runningCount) Running")
                        : (isZH ? "空闲" : "Idle")
                )
                .font(.system(size: 9.5, weight: isRunning ? .semibold : .medium, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(isRunning ? cyan : PacerPalette.tertiary)
                .lineLimit(1)
            }
            .padding(.horizontal, 6.5)
            .frame(height: 16)
            .background(
                Capsule(style: .continuous)
                    .fill(isRunning ? cyan.opacity(0.14) : PacerPalette.overlay(0.06))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(isRunning ? cyan.opacity(0.24) : PacerPalette.overlay(0.06), lineWidth: 0.5)
            )

            // Live total speed
            if let rateText = model.headerRateText {
                HStack(alignment: .firstTextBaseline, spacing: 1.5) {
                    Text(rateText)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .foregroundStyle(model.rateIsFresh ? PacerPalette.primary : PacerPalette.secondary)
                    Text("t/s")
                        .font(.system(size: 8.5, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                }
                .monospacedDigit()
                .lineLimit(1)
                .fixedSize()
            }

            Spacer(minLength: 4)

            // Right micro actions: Mark All Read + desktop app icons
            HStack(spacing: 2) {
                let apps = model.appButtonProviders
                if !apps.isEmpty {
                    ForEach(apps, id: \.self) { provider in
                        MicroHeaderAppButton(provider: provider) {
                            model.openDesktopApplication(provider)
                        }
                    }

                    Rectangle()
                        .fill(PacerPalette.hairline)
                        .frame(width: 1, height: 11)
                        .padding(.horizontal, 2)
                        .accessibilityHidden(true)
                }

                MicroHeaderIconButton(
                    symbol: "checkmark.rectangle.stack",
                    help: L10n.text("activity.mark_all_read"),
                    disabled: !model.canMarkAllRead
                ) {
                    model.markAllRead()
                }
            }
        }
        .frame(height: 24)
    }

    private var emptyTasksState: some View {
        VStack(spacing: 7) {
            HStack(spacing: 6) {
                StatusGlyph(symbol: StatusSymbols.idle, tint: PacerPalette.secondary, size: 17)
                Text(L10n.text("activity.no_tasks"))
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(PacerPalette.secondary)
                    .lineLimit(1)
            }

            if model.enabledProviders.isEmpty {
                Button {
                    model.onSettings?(nil)
                } label: {
                    Text(L10n.text("common.open_settings"))
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(PacerPalette.primary)
                        .padding(.horizontal, 10)
                        .frame(height: 22)
                        .background(PacerPalette.overlay(0.08), in: Capsule(style: .continuous))
                        .overlay(
                            Capsule(style: .continuous)
                                .strokeBorder(PacerPalette.hairline, lineWidth: 0.6)
                        )
                }
                .buttonStyle(.plain)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    // MARK: Zone 2 (Right, ~300pt) — Live Multi-Provider Quota & Balance Rings

    private var quotaRingsZone: some View {
        let providers = model.enabledProviders
        let isZH = AIDashboardPalette.isZH

        return VStack(alignment: .leading, spacing: 6) {
            quotaHeader

            if providers.isEmpty {
                VStack(spacing: 8) {
                    Text(L10n.text("provider.none_enabled"))
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(PacerPalette.tertiary)
                        .lineLimit(1)

                    Button {
                        model.onSettings?(nil)
                    } label: {
                        Text(isZH ? "前往设置启用 AI 模块" : "Open Settings to Enable AI")
                            .font(.system(size: 11, weight: .semibold))
                            .foregroundStyle(PacerPalette.primary)
                            .padding(.horizontal, 12)
                            .frame(height: 24)
                            .background(PacerPalette.overlay(0.09), in: Capsule(style: .continuous))
                            .overlay(
                                Capsule(style: .continuous)
                                    .strokeBorder(PacerPalette.hairline, lineWidth: 0.6)
                            )
                    }
                    .buttonStyle(.plain)
                }
                .frame(maxWidth: .infinity)
                .frame(height: 138, alignment: .center)
            } else {
                let columnCount = providers.count <= 2 ? 1 : 2
                let columns = Array(
                    repeating: GridItem(.flexible(), spacing: 10, alignment: .leading),
                    count: columnCount
                )

                ScrollView(.vertical) {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: columnCount == 1 ? 10 : 8) {
                        ForEach(providers, id: \.self) { provider in
                            PanoramicQuotaRingItem(model: model, provider: provider)
                        }
                    }
                    .padding(.vertical, 2)
                    .background(CompactScrollbarStyle())
                }
                .scrollIndicators(.automatic)
                .frame(height: 138)
            }
        }
    }

    private var quotaHeader: some View {
        let isZH = AIDashboardPalette.isZH
        let allRefreshing = !model.enabledProviders.isEmpty
            && model.enabledProviders.allSatisfy { model.providerRefreshing($0) }

        return HStack(spacing: 6) {
            Text(isZH ? "额度与用量" : "Quota & Usage")
                .font(.system(size: 11.5, weight: .semibold))
                .foregroundStyle(PacerPalette.secondary)
                .lineLimit(1)

            Spacer(minLength: 4)

            CodexResetCapsule(model: model)

            MicroHeaderIconButton(
                symbol: "arrow.clockwise",
                help: L10n.text("common.refresh"),
                disabled: allRefreshing
            ) {
                model.refreshQuota()
                model.refreshTaskSources()
            }
        }
        .frame(height: 24)
    }
}

// MARK: - Panoramic Task Row

@MainActor
private struct PanoramicTaskRow: View {
    let row: ActivityTaskRowPresentation
    let canOpen: Bool
    let reduceMotion: Bool
    let action: () -> Void

    @State private var hovered = false

    private var providerTint: Color {
        row.activity.provider.tint
    }

    private var modelColor: Color {
        row.activity.provider.shade(light: PacerPalette.light).opacity(row.dimmed ? 0.65 : 0.90)
    }

    private var rateColor: Color {
        row.rate?.isFresh == true && !row.dimmed ? PacerPalette.primary : PacerPalette.secondary
    }

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                let full = TaskStatusIconNSView.diameter
                let side: CGFloat = 26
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

                // Middle 2-line rich info
                VStack(alignment: .leading, spacing: 1.5) {
                    // Line 1: title + optional unread dot + provider badge
                    HStack(spacing: 5) {
                        Text(row.title)
                            .font(.system(size: 12, weight: .semibold))
                            .foregroundStyle(row.dimmed ? PacerPalette.secondary : PacerPalette.primary)
                            .lineLimit(1)
                            .truncationMode(.tail)

                        if row.unread {
                            Circle()
                                .fill(row.attention != nil ? PacerPalette.attention : providerTint)
                                .frame(width: 5, height: 5)
                                .shadow(color: (row.attention != nil ? PacerPalette.attention : providerTint).opacity(0.6), radius: 2)
                                .accessibilityHidden(true)
                        }

                        Text(row.activity.provider.displayName)
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(providerTint)
                            .padding(.horizontal, 4.5)
                            .frame(height: 13.5)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(providerTint.opacity(PacerPalette.light ? 0.11 : 0.15))
                            )
                            .fixedSize()
                    }

                    // Line 2: status + model + optional turnTime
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

                        if let turnTime = row.turnTime {
                            Text("·")
                                .foregroundStyle(PacerPalette.tertiary)
                            Text(turnTime)
                                .monospacedDigit()
                                .foregroundStyle(PacerPalette.tertiary)
                                .lineLimit(1)
                                .fixedSize()
                        }
                    }
                    .font(.system(size: 10.5, weight: .medium))
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                // Right: live speed + optional subagent count badge
                HStack(spacing: 5) {
                    if row.subagents > 0 {
                        HStack(spacing: 2) {
                            Image(systemName: "person.2")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("\(row.subagents)")
                                .font(.system(size: 9.5, weight: .semibold, design: .rounded))
                                .monospacedDigit()
                        }
                        .foregroundStyle(PacerPalette.secondary)
                        .padding(.horizontal, 5)
                        .frame(height: 16)
                        .background(
                            Capsule(style: .continuous)
                                .fill(PacerPalette.overlay(0.08))
                        )
                        .fixedSize()
                    }

                    if let rateText = row.rateText {
                        HStack(alignment: .firstTextBaseline, spacing: 1) {
                            Text(rateText)
                                .font(.system(size: 11, weight: .semibold, design: .monospaced))
                                .foregroundStyle(rateColor)
                            Text("t/s")
                                .font(.system(size: 8.5, weight: .medium))
                                .foregroundStyle(PacerPalette.tertiary)
                        }
                        .fixedSize()
                    } else if let progress = row.progressRing {
                        Text("\(Int((min(1, max(0, progress.fraction)) * 100).rounded()))%")
                            .font(.system(size: 11, weight: .semibold, design: .monospaced))
                            .foregroundStyle(TaskRowView.color(row))
                            .fixedSize()
                    }
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3.5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered && canOpen ? PacerPalette.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .disabled(!canOpen)
        .onHover { hovered = $0 }
        .help(canOpen ? row.title : row.status)
    }
}

// MARK: - Panoramic Quota & Balance Ring Item

@MainActor
private struct PanoramicQuotaRingItem: View {
    @ObservedObject var model: IslandModel
    let provider: AgentProvider

    @State private var hovered = false

    private var descriptor: HarnessDescriptor? {
        HarnessRegistry.descriptor(for: provider)
    }

    var body: some View {
        let info = buildReadingInfo()
        let hasError = info.hasError

        Button {
            if hasError {
                model.retryQuotaConnection(for: provider)
            }
        } label: {
            HStack(spacing: 8.5) {
                ConcentricQuotaRing(
                    outerFraction: info.outerFraction,
                    innerFraction: info.innerFraction,
                    centerText: info.centerText,
                    tint: info.ringTint,
                    stale: info.stale
                )

                VStack(alignment: .leading, spacing: 1.5) {
                    // Provider name + error/refresh dot
                    HStack(spacing: 4) {
                        Text(provider.displayName)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(provider.tint)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)

                        if model.providerRefreshing(provider) {
                            Circle()
                                .fill(provider.tint.opacity(0.75))
                                .frame(width: 4.5, height: 4.5)
                                .accessibilityHidden(true)
                        } else if hasError {
                            Image(systemName: "exclamationmark.circle.fill")
                                .font(.system(size: 9.5, weight: .semibold))
                                .foregroundStyle(PacerPalette.attention)
                                .accessibilityHidden(true)
                        }
                    }

                    // Detail line 1
                    Text(info.primaryDetail)
                        .font(.system(size: 10.5, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(info.primaryDetailTint)
                        .lineLimit(1)
                        .minimumScaleFactor(0.76)
                        .allowsTightening(true)

                    // Detail line 2
                    if !info.secondaryDetail.isEmpty {
                        Text(info.secondaryDetail)
                            .font(.system(size: 9.5, weight: .medium))
                            .monospacedDigit()
                            .foregroundStyle(hasError ? PacerPalette.attention.opacity(0.9) : PacerPalette.tertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(hovered && hasError ? PacerPalette.hover : .clear)
            )
            .contentShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
        .buttonStyle(.plain)
        .allowsHitTesting(hasError)
        .onHover { hovered = $0 }
        .opacity(info.stale ? 0.68 : 1.0)
        .help(info.helpText)
    }

    private struct ReadingInfo {
        let outerFraction: Double?
        let innerFraction: Double?
        let centerText: String
        let ringTint: Color
        let primaryDetail: String
        let primaryDetailTint: Color
        let secondaryDetail: String
        let stale: Bool
        let hasError: Bool
        let helpText: String
    }

    private func buildReadingInfo() -> ReadingInfo {
        let error = model.providerQuotaError(provider)
        let hasError = error != nil
        let isZH = AIDashboardPalette.isZH

        if descriptor?.hasQuotaWindows == true {
            let fiveHourWindow = model.providerWindow(provider, period: .fiveHour)
            let weeklyWindow = model.providerWindow(provider, period: .weekly)
            let fiveHourReading = QuotaRingReading(quota: model.dashboardQuota(provider: provider, period: .fiveHour), now: model.now)
            let weeklyReading = QuotaRingReading(quota: model.dashboardQuota(provider: provider, period: .weekly), now: model.now)

            let h5Fraction = fiveHourWindow?.remainingPercent.map { min(1, max(0, $0 / 100)) } ?? fiveHourReading.fraction
            let w7Fraction = weeklyWindow?.remainingPercent.map { min(1, max(0, $0 / 100)) } ?? weeklyReading.fraction

            let outer = h5Fraction ?? w7Fraction
            let inner = (h5Fraction != nil && w7Fraction != nil) ? w7Fraction : nil
            let centerText = outer.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"

            let primaryDetail: String
            if let h5 = h5Fraction, let w7 = w7Fraction {
                primaryDetail = "5h \(Int((h5 * 100).rounded()))% · 7d \(Int((w7 * 100).rounded()))%"
            } else if let h5 = h5Fraction {
                primaryDetail = "5h \(Int((h5 * 100).rounded()))%"
            } else if let w7 = w7Fraction {
                primaryDetail = "7d \(Int((w7 * 100).rounded()))%"
            } else if model.providerRefreshing(provider) {
                primaryDetail = "…"
            } else {
                primaryDetail = "—"
            }

            let secondaryDetail: String
            if hasError {
                secondaryDetail = model.providerFreshnessText(provider)
            } else if let s5 = fiveHourWindow?.remainingSeconds(at: model.now), s5 > 0 {
                secondaryDetail = (isZH ? "5h ↻ " : "5h resets ") + CompactDuration.short(s5)
            } else if let s7 = weeklyWindow?.remainingSeconds(at: model.now), s7 > 0 {
                secondaryDetail = (isZH ? "7d ↻ " : "7d resets ") + CompactDuration.short(s7)
            } else {
                secondaryDetail = model.providerFreshnessText(provider)
            }

            let stale = fiveHourReading.stale || weeklyReading.stale || hasError
            return ReadingInfo(
                outerFraction: outer,
                innerFraction: inner,
                centerText: centerText,
                ringTint: provider.tint,
                primaryDetail: primaryDetail,
                primaryDetailTint: outer == nil ? PacerPalette.tertiary : PacerPalette.primary,
                secondaryDetail: secondaryDetail,
                stale: stale,
                hasError: hasError,
                helpText: error ?? "\(provider.displayName) · \(primaryDetail) · \(secondaryDetail)"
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

            let centerText = outer.map { "\(Int(($0 * 100).rounded()))%" } ?? "—"

            let primaryDetail: String
            if let balance = wallet.balance {
                primaryDetail = DeepSeekWallet.compactAmount(balance.total)
            } else if model.deepseekRefreshing {
                primaryDetail = "…"
            } else {
                primaryDetail = "—"
            }

            let primaryDetailTint: Color = wallet.state == .exhausted
                ? PacerPalette.danger
                : wallet.state == .low ? PacerPalette.attention
                : wallet.balance == nil ? PacerPalette.tertiary : PacerPalette.primary

            let secondaryDetail = error ?? model.deepseekBalanceFreshness
            return ReadingInfo(
                outerFraction: outer,
                innerFraction: nil,
                centerText: centerText,
                ringTint: ringTint,
                primaryDetail: primaryDetail,
                primaryDetailTint: primaryDetailTint,
                secondaryDetail: secondaryDetail,
                stale: wallet.state == .stale || hasError,
                hasError: hasError,
                helpText: error ?? "\(provider.displayName) · \(primaryDetail) · \(secondaryDetail)"
            )
        }

        if descriptor?.reportsAccountCredits == true {
            let reading = model.harnessCredits[provider]?.reading(at: model.now)
            let outer = reading?.monthlyFraction ?? reading?.fraction
            let unavailable = model.harnessAccount(provider)?.state == .unavailable
            let stale = unavailable || hasError
            let centerText = (reading?.percent ?? outer.map { $0 * 100 }).map { "\(Int($0.rounded()))%" } ?? "—"

            let primaryDetail: String
            if let reading {
                primaryDetail = HarnessAccountCredits.compactAmount(reading.remaining)
            } else {
                primaryDetail = "—"
            }

            let secondaryDetail: String
            if hasError {
                secondaryDetail = model.providerFreshnessText(provider)
            } else if unavailable {
                secondaryDetail = L10n.text("common.not_updated")
            } else if let resetsAt = reading?.monthly?.refreshesAt {
                let sec = resetsAt.timeIntervalSince(model.now)
                secondaryDetail = sec > 0
                    ? (isZH ? "↻ " : "Resets ") + CompactDuration.short(sec)
                    : (reading?.plan ?? "")
            } else {
                secondaryDetail = reading?.plan ?? ""
            }

            return ReadingInfo(
                outerFraction: outer,
                innerFraction: nil,
                centerText: centerText,
                ringTint: provider.tint,
                primaryDetail: primaryDetail,
                primaryDetailTint: reading == nil ? PacerPalette.tertiary : PacerPalette.primary,
                secondaryDetail: secondaryDetail,
                stale: stale,
                hasError: hasError,
                helpText: error ?? "\(provider.displayName) · \(primaryDetail)"
            )
        }

        return ReadingInfo(
            outerFraction: nil,
            innerFraction: nil,
            centerText: "—",
            ringTint: provider.tint,
            primaryDetail: "—",
            primaryDetailTint: PacerPalette.tertiary,
            secondaryDetail: model.providerFreshnessText(provider),
            stale: false,
            hasError: hasError,
            helpText: provider.displayName
        )
    }
}

// MARK: - 38×38 Concentric Quota Ring

@MainActor
private struct ConcentricQuotaRing: View {
    let outerFraction: Double?
    let innerFraction: Double?
    let centerText: String
    let tint: Color
    let stale: Bool

    var body: some View {
        ZStack {
            Circle()
                .stroke(
                    PacerPalette.track,
                    style: StrokeStyle(
                        lineWidth: 3.2,
                        lineCap: .round,
                        dash: outerFraction == nil ? [2.5, 3.5] : []
                    )
                )

            if let outerFraction, outerFraction > 0 {
                Circle()
                    .trim(from: 0, to: CGFloat(min(1, max(0, outerFraction))))
                    .stroke(tint, style: StrokeStyle(lineWidth: 3.2, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                    .shadow(color: tint.opacity(PacerPalette.light ? 0.14 : 0.34), radius: 2.5)
            }

            if let innerFraction {
                Circle()
                    .stroke(PacerPalette.track.opacity(0.75), lineWidth: 2.0)
                    .padding(4.8)

                if innerFraction > 0 {
                    Circle()
                        .trim(from: 0, to: CGFloat(min(1, max(0, innerFraction))))
                        .stroke(tint.opacity(0.78), style: StrokeStyle(lineWidth: 2.0, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .padding(4.8)
                }
            }

            Text(centerText)
                .font(.system(size: innerFraction != nil ? 8.5 : 9.5, weight: .bold, design: .rounded))
                .monospacedDigit()
                .foregroundStyle(outerFraction == nil ? PacerPalette.tertiary : PacerPalette.primary)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
        }
        .frame(width: 38, height: 38)
        .opacity(stale ? 0.58 : 1.0)
        .accessibilityHidden(true)
    }
}

// MARK: - Micro Header Controls & Pulse Dot

@MainActor
private struct MicroHeaderIconButton: View {
    let symbol: String
    let help: String
    var disabled: Bool = false
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(hovered && !disabled ? PacerPalette.primary : PacerPalette.secondary)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(hovered && !disabled ? PacerPalette.hover : .clear)
                )
                .contentShape(Circle())
                .opacity(disabled ? 0.36 : 1.0)
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .onHover { hovered = $0 }
        .help(help)
        .accessibilityLabel(help)
    }
}

@MainActor
private struct MicroHeaderAppButton: View {
    let provider: AgentProvider
    let action: () -> Void

    @State private var hovered = false

    var body: some View {
        let label = L10n.text("activity.open_app", provider.displayName)
        Button(action: action) {
            ProviderAppIcon(provider: provider, size: 14, outline: true)
                .foregroundStyle(hovered ? PacerPalette.primary : PacerPalette.secondary)
                .frame(width: 22, height: 22)
                .background(
                    Circle()
                        .fill(hovered ? PacerPalette.hover : .clear)
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

@MainActor
private struct LiveStatusPulseDot: View {
    let tint: Color
    var diameter: CGFloat = 4.5
    let animates: Bool

    @State private var pulsing = false

    var body: some View {
        ZStack {
            if animates {
                Circle()
                    .fill(tint.opacity(pulsing ? 0.14 : 0.45))
                    .frame(width: pulsing ? diameter * 2.0 : diameter, height: pulsing ? diameter * 2.0 : diameter)
            }
            Circle()
                .fill(tint)
                .frame(width: diameter, height: diameter)
                .shadow(color: tint.opacity(0.65), radius: 2.5)
        }
        .frame(width: diameter * 2, height: diameter * 2)
        .onAppear {
            guard animates else { return }
            withAnimation(.easeInOut(duration: 1.15).repeatForever(autoreverses: true)) {
                pulsing = true
            }
        }
    }
}
