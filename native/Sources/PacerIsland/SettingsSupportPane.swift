import AppKit
import PacerCore
import SwiftUI

/// Independent standalone edition notice: completely disconnected from upstream
/// repositories, update feeds, donations, and external links.
struct SettingsSupportPane: View {
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        VStack(spacing: 12) {
            hero
            MainCard(title: isZH ? "独立版本说明" : "Standalone Custom Build") {
                CardRow(
                    title: isZH ? "已断开所有外部连接与上游更新源" : "Disconnected from all upstream links and remote update feeds",
                    detail: isZH
                        ? "本应用为独立本地定制版本，不会请求上游仓库的更新接口，也不包含任何外部推广、打赏或交流群链接。"
                        : "This is an independent local custom build with no upstream update checks, donation links, or external community links."
                ) {
                    EmptyView()
                }
            }
        }
    }

    private var hero: some View {
        HStack(spacing: 16) {
            Image(nsImage: NSApp.applicationIconImage).resizable().interpolation(.high)
                .frame(width: 60, height: 60).shadow(color: .black.opacity(0.25), radius: 6, y: 2)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text("OrbitIsland·环屿")
                    .font(.system(size: 17, weight: .semibold))
                Text(isZH ? "已彻底断开与原代码仓库的所有在线联系。" : "Completely decoupled from the upstream repository.")
                    .font(.system(size: 12.5)).foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 20).padding(.vertical, 18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            ZStack {
                MainPalette.card
                LinearGradient(colors: [AgentProvider.codex.tint.opacity(0.16), AgentProvider.claude.tint.opacity(0.12),
                                        AgentProvider.deepseek.tint.opacity(0.16)],
                               startPoint: .topLeading, endPoint: .bottomTrailing)
            }
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(MainPalette.cardBorder))
        .accessibilityElement(children: .combine)
    }
}

/// A row that opens a GitHub form in the browser, lit on hover.
private struct SupportLinkRow: View {
    let title: String
    let symbol: String
    let tint: Color
    let url: URL
    @State private var hovering = false

    var body: some View {
        Button { NSWorkspace.shared.open(url) } label: {
            HStack(spacing: 10) {
                SettingsIconTile(symbol: symbol, tint: tint)
                Text(title).font(.system(size: 13))
                Spacer(minLength: 8)
                Image(systemName: "arrow.up.right").font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(hovering ? Color.primary : Color.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .help(url.absoluteString)
    }
}

/// The QQ group in the feedback card: its number, a copy button and its code.
private struct QQGroupRow: View {
    private let code = ProjectSupport.qqGroupCode()
    @State private var copied = false
    @State private var copyReset: Task<Void, Never>?

    var body: some View {
        HStack(spacing: 10) {
            SettingsIconTile(symbol: "person.2.fill", tint: Color(red: 0.07, green: 0.72, blue: 0.96))
            VStack(alignment: .leading, spacing: 1) {
                Text(L10n.text("support.qq.title")).font(.system(size: 13))
                Text(L10n.text("support.qq.number", ProjectSupport.qqGroupNumber)).font(.system(size: 11.5))
                    .foregroundStyle(.secondary).monospacedDigit().textSelection(.enabled)
            }
            Spacer(minLength: 8)
            HStack(spacing: 6) {
                Button(L10n.text(copied ? "support.share.copied" : "support.qq.copy"), action: copyNumber)
                if let code { SupportCodeButton(code: code, expands: false) }
            }
            .buttonStyle(.main)
        }
    }

    private func copyNumber() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(ProjectSupport.qqGroupNumber, forType: .string)
        copied = true
        copyReset?.cancel()
        copyReset = Task {
            try? await Task.sleep(for: .seconds(2))
            guard !Task.isCancelled else { return }
            copied = false
        }
    }
}

/// A QR code, shown on request: a payment app's on white, the QQ group's on
/// its own dark card, so each scans in dark Settings too.
struct SupportCodeButton: View {
    let code: ProjectSupport.Code
    /// Coffee buttons fill their card; a row's button keeps to its label.
    var expands = true
    @State private var showing = false
    @State private var escapeMonitor: Any?

    var body: some View {
        Button { showing.toggle() } label: {
            Label(L10n.text(code.titleKey), systemImage: "qrcode").frame(maxWidth: expands ? .infinity : nil)
        }
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            VStack(spacing: 8) {
                if let image = NSImage(contentsOf: code.image) {
                    Image(nsImage: image).resizable().interpolation(.high).scaledToFit()
                        .frame(width: 220, height: 220)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                }
                Text(L10n.text(code.hintKey)).font(.system(size: 12)).foregroundStyle(.secondary)
            }
            .padding(12)
        }
        .onChange(of: showing) { _, open in
            if open { watchEscape() } else { stopWatchingEscape() }
        }
        .onDisappear(perform: stopWatchingEscape)
    }

    /// Settings closes on Esc, so the open popover claims the key first.
    private func watchEscape() {
        escapeMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 53 else { return event }
            showing = false
            return nil
        }
    }

    private func stopWatchingEscape() {
        if let escapeMonitor { NSEvent.removeMonitor(escapeMonitor) }
        escapeMonitor = nil
    }
}
