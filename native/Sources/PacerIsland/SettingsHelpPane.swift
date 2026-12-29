import AppKit
import PacerCore
import SwiftUI

/// Comprehensive illustrated Help center covering the panoramic Dynamic Island,
/// all 8 modules, widgets (NetEase lyrics, Open-Meteo weather, calendar, todo,
/// Pomodoro/system monitor, file shelf), gestures & shortcuts, collapsed bar,
/// AI task rows, and everyday workflows. Purely local with zero external links.
struct SettingsHelpPane: View {
    var onShowWelcome: (() -> Void)?
    /// Turns the window to another page, such as a step's settings.
    var openPane: ((SettingsDestination) -> Void)?
    @AppStorage("islandDisplayMode") private var displayMode = ""
    private var menuBar: Bool { displayMode == IslandDisplayMode.menuBar.rawValue }
    private var isZH: Bool { L10n.language == .simplifiedChinese }
    @State private var tab: HelpTab
    /// The tallest tab seen so far, so switching never makes the card jump.
    @State private var paneHeight: CGFloat = 0

    init(onShowWelcome: (() -> Void)? = nil, openPane: ((SettingsDestination) -> Void)? = nil, tab: HelpTab = .overview) {
        self.onShowWelcome = onShowWelcome
        self.openPane = openPane
        _tab = State(initialValue: tab)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                if let onShowWelcome {
                    QuickTile(
                        symbol: "hand.wave",
                        title: L10n.text("help.quick.welcome"),
                        detail: L10n.text("help.quick.welcome_detail"),
                        action: onShowWelcome
                    )
                }
                if let openPane {
                    QuickTile(
                        symbol: "sparkles.rectangle.stack",
                        title: isZH ? "小组件设置" : "Widget Settings",
                        detail: isZH ? "配置音乐歌词、城市天气、日历与番茄钟" : "Configure lyrics, weather, calendar & focus",
                        action: { openPane(.page(.widgets)) }
                    )
                    QuickTile(
                        symbol: "rectangle.split.1x2",
                        title: isZH ? "折叠与展开布局" : "Island Layout",
                        detail: isZH ? "自定义折叠栏组件与宽景模块开关" : "Customize collapsed bar and panoramic tabs",
                        action: { openPane(.editor(.collapsedBar)) }
                    )
                }
            }
            .fixedSize(horizontal: false, vertical: true)

            VStack(alignment: .leading, spacing: 14) {
                HelpTabBar(selection: $tab)
                ZStack(alignment: .topLeading) {
                    pane(tab)
                        .id(tab)
                        .transition(WelcomeMotion.page)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { paneHeight = max(paneHeight, $0) }
                }
                .frame(maxWidth: .infinity, minHeight: paneHeight, alignment: .topLeading)
            }
            .padding(EdgeInsets(top: 12, leading: 16, bottom: 16, trailing: 16))
            .frame(maxWidth: .infinity, alignment: .leading)
            .mainCardSurface(radius: 14)
        }
    }

    @ViewBuilder private func pane(_ tab: HelpTab) -> some View {
        switch tab {
        case .overview:
            HelpPanoramicOverviewGuide(openPane: openPane)
        case .widgets:
            HelpWidgetsIllustratedGuide(openPane: openPane)
        case .gestures:
            HelpGesturesShortcutsGuide(openPane: openPane)
        case .bar:
            VStack(alignment: .leading, spacing: 14) {
                HelpBarGuide(menuBar: menuBar)
                HelpCollapsedWidgetsLegend(openPane: openPane)
            }
        case .task:
            TaskRowGuide(style: .help)
        case .everyday:
            VStack(alignment: .leading, spacing: 18) {
                HelpEverydayGuide(openPane: openPane, menuBar: menuBar)
                Divider()
                CollaborationIntro(mode: .help, openSettings: { openPane?(.page(.collaboration)) })
            }
        }
    }
}

/// Help's six comprehensive illustrated topics.
enum HelpTab: CaseIterable {
    case overview, widgets, gestures, bar, task, everyday

    var title: String {
        let isZH = L10n.language == .simplifiedChinese
        switch self {
        case .overview: return isZH ? "宽景总览" : "Overview"
        case .widgets: return isZH ? "扩展模块" : "Widgets"
        case .gestures: return isZH ? "手势与快捷键" : "Shortcuts"
        case .bar: return L10n.text("help.tab.bar")
        case .task: return L10n.text("help.tab.task")
        case .everyday: return isZH ? "操作与协作" : "Actions"
        }
    }
}

/// The topics as a clean horizontal tab bar at the top of the card.
private struct HelpTabBar: View {
    @Binding var selection: HelpTab
    @Environment(\.pacerAccent) private var accent

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 4) {
                ForEach(HelpTab.allCases, id: \.self) { tab in
                    let selected = tab == selection
                    Button { withAnimation(.easeInOut(duration: 0.2)) { selection = tab } } label: {
                        HStack(spacing: 6) {
                            icon(tab)
                            Text(tab.title)
                                .font(.system(size: 12.5, weight: selected ? .semibold : .medium))
                                .foregroundStyle(selected ? Color.primary : Color.secondary)
                                .lineLimit(1)
                        }
                        .padding(.leading, 9)
                        .padding(.trailing, 11)
                        .frame(height: 30)
                        .background(MainPalette.fill.opacity(selected ? 1 : 0), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(tab.title)
                    .accessibilityAddTraits(selected ? [.isButton, .isSelected] : .isButton)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(L10n.text("settings.pane.help"))
    }

    @ViewBuilder private func icon(_ tab: HelpTab) -> some View {
        switch tab {
        case .overview:
            Image(systemName: "rectangle.3.group.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).frame(width: 15, height: 15)
        case .widgets:
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).frame(width: 15, height: 15)
        case .gestures:
            Image(systemName: "hand.draw.fill")
                .font(.system(size: 12, weight: .semibold)).foregroundStyle(accent).frame(width: 15, height: 15)
        case .bar:
            BarMark().frame(width: 15, height: 15).foregroundStyle(accent)
        case .task:
            TaskMark().frame(width: 15, height: 15).foregroundStyle(accent)
        case .everyday:
            Image(systemName: "cursorarrow")
                .font(.system(size: 12.5, weight: .medium)).foregroundStyle(accent).frame(width: 15, height: 15)
        }
    }
}

// MARK: - Tab 1: Illustrated Panoramic Overview

private struct HelpPanoramicOverviewGuide: View {
    let openPane: ((SettingsDestination) -> Void)?
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(
                isZH
                    ? "灵动岛采用「顶部栏锁定宽度 + 下方宽景面板（720 × 176pt）」设计：展开时不会拉宽或挤占菜单栏图标，下方横向排布核心信息，一屏尽览。"
                    : "The Dynamic Island locks its top header width on expand while revealing a wide, low-profile panoramic deck (720 × 176pt) underneath."
            )
            .font(.system(size: 12.5))
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

            // Crisp live-styled vector illustration of the real panoramic island
            panoramicIllustration

            // 8 modules summary grid
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 9) {
                moduleRow(symbol: "square.grid.2x2.fill", tint: Color(red: 0.35, green: 0.84, blue: 1.0),
                          title: isZH ? "环屿首页" : "OrbitIsland Home",
                          detail: isZH ? "四栏宽景舞台：时钟天气、点阵月历、AI 任务与配额环、迷你音乐。" : "4-zone stage: clock & weather, dot calendar, AI tasks & quotas, mini music.")
                moduleRow(symbol: "sparkles", tint: Color(red: 0.92, green: 0.56, blue: 0.36),
                          title: isZH ? "AI 任务指挥台" : "AI Command Center",
                          detail: isZH ? "左侧展示 Codex / Claude / DeepSeek / Antigravity 实时任务，右侧展示多服务额度环。" : "Live multi-agent tasks on the left with provider quota gauges on the right.")
                moduleRow(symbol: "music.note", tint: Color(red: 1.0, green: 0.27, blue: 0.34),
                          title: isZH ? "音乐与滚动歌词" : "Music & Lyrics",
                          detail: isZH ? "深度适配网易云音乐，黑胶唱片 + 频谱动效 + 双语滚动歌词，点击歌词行即可校准。" : "NetEase & system playback with spinning vinyl, spectrum, and tap-to-sync lyrics.")
                moduleRow(symbol: "cloud.sun.fill", tint: Color(red: 1.0, green: 0.72, blue: 0.24),
                          title: isZH ? "天气全景" : "Weather Panorama",
                          detail: isZH ? "免 Key 自动定位或手动城市搜索，体感/湿度/风速与未来 4 小时气温柱一目了然。" : "Key-free Open-Meteo forecasts with 2×2 metrics and 4-hour temperature bars.")
                moduleRow(symbol: "calendar", tint: Color(red: 0.13, green: 0.77, blue: 0.37),
                          title: isZH ? "日历与时钟" : "Calendar & Clock",
                          detail: isZH ? "双色大时钟、农历日期、支持周一/周日起始的交互月历，以及系统日历日程时间轴。" : "Dual-tone clock, lunar date, interactive monthly grid, and macOS Calendar events.")
                moduleRow(symbol: "checklist", tint: Color(red: 0.20, green: 0.80, blue: 0.46),
                          title: isZH ? "待办清单" : "Todo List",
                          detail: isZH ? "纯本地持久化保存，左侧回车速记与状态筛选，右侧随时勾选完成或清理。" : "Local JSON checklist with quick-add input, status filters, and instant completion.")
                moduleRow(symbol: "timer", tint: Color(red: 1.0, green: 0.45, blue: 0.28),
                          title: isZH ? "番茄钟与系统监控" : "Focus & System",
                          detail: isZH ? "自定义专注/短休时长与完成提醒，同屏查看 CPU / 内存 / 电池健康度与本地速记便签。" : "Custom Pomodoro presets, completion alerts, live CPU/RAM/Battery, and scratchpad.")
                moduleRow(symbol: "tray.and.arrow.down.fill", tint: Color(red: 0.56, green: 0.44, blue: 0.98),
                          title: isZH ? "文件暂存托盘" : "File Staging Shelf",
                          detail: isZH ? "直接把文件拖到折叠岛即可自动展开暂存，支持随时拖出到其他应用或一键隔空投送。" : "Drag files onto the collapsed island to auto-stage, drag out, or send via AirDrop.")
            }
        }
    }

    private var panoramicIllustration: some View {
        VStack(spacing: 0) {
            // Top locked-width collapsed bar illustration
            HStack(spacing: 8) {
                HStack(spacing: 4) {
                    Circle().fill(Color(red: 0.35, green: 0.84, blue: 1.0)).frame(width: 7, height: 7)
                    Text(isZH ? "♪ 晴天 · 周杰伦" : "♪ Playing Lyrics")
                        .font(.system(size: 9.5, weight: .medium))
                        .foregroundStyle(.white.opacity(0.85))
                }
                Spacer(minLength: 16)
                HStack(spacing: 5) {
                    Image(systemName: "sun.max.fill").font(.system(size: 9)).foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.26))
                    Text("23°").font(.system(size: 9.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    Circle().stroke(Color(red: 0.35, green: 0.84, blue: 1.0), lineWidth: 1.8).frame(width: 9, height: 9)
                }
            }
            .padding(.horizontal, 12)
            .frame(width: 248, height: 24)
            .background(Color(white: 0.08), in: UnevenRoundedRectangle(topLeadingRadius: 10, topTrailingRadius: 10, style: .continuous))
            .overlay(alignment: .trailing) {
                Text(isZH ? "← 折叠栏宽度锁定" : "← Locked width")
                    .font(.system(size: 9.5, weight: .medium))
                    .foregroundStyle(.secondary)
                    .fixedSize()
                    .offset(x: 96)
            }

            // Expanded wide panoramic stage illustration
            VStack(spacing: 9) {
                // Tab bar
                HStack(spacing: 7) {
                    Text("OrbitIsland·环屿")
                        .font(.system(size: 9.5, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 2.5)
                        .background(Color.white.opacity(0.16), in: Capsule())
                    ForEach(["sparkles", "music.note", "cloud.sun.fill", "calendar", "checklist", "timer", "tray.and.arrow.down"], id: \.self) { sym in
                        Image(systemName: sym)
                            .font(.system(size: 9.5, weight: .medium))
                            .foregroundStyle(.white.opacity(0.55))
                    }
                    Spacer(minLength: 0)
                    Text(isZH ? "双指横滑 / ⌘1~⌘8 切换" : "2-finger swipe / ⌘1–⌘8")
                        .font(.system(size: 9, weight: .medium))
                        .foregroundStyle(.white.opacity(0.45))
                }

                // 4-zone home mockup
                HStack(spacing: 8) {
                    // Zone 1: Clock + Weather
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isZH ? "晴朗 23°" : "Clear 23°").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.62))
                        HStack(spacing: 0) {
                            Text("12").foregroundStyle(.white)
                            Text(":00").foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.04))
                        }
                        .font(.system(size: 19, weight: .bold, design: .rounded))
                        Text("▾14°  ▴24°").font(.system(size: 8, weight: .semibold)).foregroundStyle(Color(red: 0.35, green: 0.78, blue: 0.98))
                    }
                    .frame(width: 78, alignment: .leading)

                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 54)

                    // Zone 2: Dot calendar
                    VStack(spacing: 3) {
                        ForEach(0..<4, id: \.self) { row in
                            HStack(spacing: 3) {
                                ForEach(0..<7, id: \.self) { col in
                                    RoundedRectangle(cornerRadius: 1.5)
                                        .fill(row == 1 && col == 3 ? Color(red: 1.0, green: 0.62, blue: 0.04) : Color(red: 0.13, green: 0.77, blue: 0.37).opacity(row == 3 && col > 4 ? 0.25 : 0.85))
                                        .frame(width: 6.5, height: 6.5)
                                }
                            }
                        }
                    }
                    .frame(width: 70)

                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 54)

                    // Zone 3: Hero AI Tasks + Quotas
                    VStack(alignment: .leading, spacing: 5) {
                        HStack(spacing: 5) {
                            Circle().stroke(Color(red: 0.35, green: 0.84, blue: 1.0), lineWidth: 2).frame(width: 10, height: 10)
                            Text(isZH ? "Codex · 正在构建项目" : "Codex · Building app")
                                .font(.system(size: 9, weight: .semibold)).foregroundStyle(.white.opacity(0.92)).lineLimit(1)
                            Spacer(minLength: 0)
                            Text("68%").font(.system(size: 8.5, weight: .bold, design: .rounded)).foregroundStyle(Color(red: 0.35, green: 0.84, blue: 1.0))
                        }
                        HStack(spacing: 5) {
                            ForEach([("Codex", "84%", Color(red: 0.35, green: 0.84, blue: 1.0)),
                                     ("Claude", "72%", Color(red: 0.92, green: 0.56, blue: 0.36)),
                                     ("DeepSeek", "¥18", Color(red: 0.45, green: 0.60, blue: 1.0))], id: \.0) { item in
                                HStack(spacing: 3.5) {
                                    Circle().stroke(item.2, lineWidth: 1.8).frame(width: 8, height: 8)
                                    Text(item.1).font(.system(size: 8.5, weight: .semibold, design: .rounded)).foregroundStyle(.white.opacity(0.85))
                                }
                                .padding(.horizontal, 6)
                                .padding(.vertical, 3.5)
                                .background(Color.white.opacity(0.08), in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                            }
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)

                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 54)

                    // Zone 4: Mini Music
                    HStack(spacing: 7) {
                        RoundedRectangle(cornerRadius: 7)
                            .fill(LinearGradient(colors: [Color(red: 0.96, green: 0.27, blue: 0.34), Color(red: 0.42, green: 0.30, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 34, height: 34)
                            .overlay(Image(systemName: "music.note").font(.system(size: 12, weight: .semibold)).foregroundStyle(.white))
                        VStack(alignment: .leading, spacing: 3) {
                            Text(isZH ? "晴天" : "Music").font(.system(size: 9.5, weight: .semibold)).foregroundStyle(.white)
                            HStack(spacing: 6) {
                                Image(systemName: "backward.fill")
                                Image(systemName: "pause.fill")
                                Image(systemName: "forward.fill")
                            }
                            .font(.system(size: 8))
                            .foregroundStyle(.white.opacity(0.8))
                        }
                    }
                    .frame(width: 96, alignment: .leading)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .frame(maxWidth: .infinity)
            .background(Color(white: 0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).strokeBorder(Color.white.opacity(0.10)))
            .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .accessibilityHidden(true)
    }

    private func moduleRow(symbol: String, tint: Color, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 9) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 24, height: 24)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.system(size: 12, weight: .semibold))
                Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(9)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(MainPalette.fill.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

// MARK: - Tab 2: Illustrated Widgets Guide

private struct HelpWidgetsIllustratedGuide: View {
    let openPane: ((SettingsDestination) -> Void)?
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            illustratedFeatureCard(
                accent: Color(red: 1.0, green: 0.27, blue: 0.34),
                title: isZH ? "音乐播放与网易云实时歌词" : "Music & NetEase Synced Lyrics",
                bullets: isZH ? [
                    "零权限即可通过系统音频状态感知网易云播放/暂停，并自动匹配歌曲 ID 拉取官方 LRC 与翻译。",
                    "在「系统设置 → 隐私与安全性 → 辅助功能」勾选本应用后，开启网易云「桌面歌词」可实时自动同步播放进度与歌词（菜单栏歌词为网易云图片渲染，系统无法读取文字）。",
                    "如遇蓝牙耳机延迟或关闭桌面歌词时，在音乐详情页点击当前正在唱的那句歌词即可一键校准，或在「小组件」设置默认偏移。"
                ] : [
                    "Detects NetEase Cloud Music play/pause with zero permissions and fetches official LRC + translations automatically.",
                    "Grant Accessibility permission and keep NetEase Desktop Lyrics on for live playhead sync (NetEase draws menu-bar lyrics as a raster image without accessible text).",
                    "Click any lyric line in the Music tab to align timing instantly, or configure a default offset in Widget Settings."
                ]
            ) {
                // Mini Music visual diagram
                HStack(spacing: 10) {
                    ZStack(alignment: .trailing) {
                        Circle()
                            .fill(Color(white: 0.14))
                            .frame(width: 44, height: 44)
                            .overlay(Circle().stroke(Color.white.opacity(0.16), lineWidth: 1))
                            .offset(x: 12)
                        RoundedRectangle(cornerRadius: 8)
                            .fill(LinearGradient(colors: [Color(red: 0.96, green: 0.27, blue: 0.34), Color(red: 0.42, green: 0.30, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing))
                            .frame(width: 44, height: 44)
                            .overlay(Image(systemName: "music.note").font(.system(size: 15, weight: .bold)).foregroundStyle(.white))
                    }
                    .frame(width: 56, height: 44, alignment: .leading)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(isZH ? "刮风这天 我试过握着你手" : "Synced active lyric line")
                            .font(.system(size: 10.5, weight: .bold)).foregroundStyle(.white)
                        Text(isZH ? "但偏偏 雨渐渐 大到我看你不见" : "Next upcoming lyric line")
                            .font(.system(size: 9.5)).foregroundStyle(.white.opacity(0.45))
                        Text(isZH ? "点击任意歌词行 · 一键对齐" : "Tap any line to sync")
                            .font(.system(size: 8.5, weight: .semibold))
                            .foregroundStyle(Color(red: 0.20, green: 0.80, blue: 0.46))
                            .padding(.horizontal, 6).padding(.vertical, 2)
                            .background(Color(red: 0.20, green: 0.80, blue: 0.46).opacity(0.16), in: Capsule())
                    }
                }
                .padding(10)
                .frame(width: 218, alignment: .leading)
                .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            illustratedFeatureCard(
                accent: Color(red: 0.22, green: 0.68, blue: 0.98),
                title: isZH ? "天气全景与日历时钟" : "Weather Panorama & Calendar",
                bullets: isZH ? [
                    "天气基于免费免 Key 的 Open-Meteo 接口，支持自动定位（含 IP 定位兜底）与手动搜索切换全球城市。",
                    "日历支持 12/24 小时制、农历日期开关，且「每周起始日（周一/周日）」会同步作用于首页点阵月历与日历详情。",
                    "授权系统「日历」权限后，右侧时间轴会实时显示近期日程并在月历日期下方标注彩色圆点。"
                ] : [
                    "Key-free Open-Meteo weather with automatic location (plus IP fallback) and manual city search.",
                    "Calendar supports 12/24h clock, lunar date toggle, and Monday/Sunday week start synced across Home and Calendar.",
                    "Connect macOS Calendar to see upcoming events and colored day dots."
                ]
            ) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        Image(systemName: "sun.max.fill").font(.system(size: 16)).foregroundStyle(Color(red: 1.0, green: 0.78, blue: 0.26))
                        Text("23°").font(.system(size: 16, weight: .bold, design: .rounded)).foregroundStyle(.white)
                        Text(isZH ? "未来 4 小时" : "4h Trend").font(.system(size: 8.5)).foregroundStyle(.white.opacity(0.55))
                    }
                    .frame(width: 58)
                    Rectangle().fill(Color.white.opacity(0.10)).frame(width: 1, height: 48)
                    VStack(alignment: .leading, spacing: 3) {
                        HStack(spacing: 0) {
                            Text("13").foregroundStyle(.white)
                            Text(":20").foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.04))
                        }
                        .font(.system(size: 16, weight: .bold, design: .rounded))
                        Text(isZH ? "12月29日 · 星期二" : "Dec 29 · Tue")
                            .font(.system(size: 9)).foregroundStyle(.white.opacity(0.8))
                        Text(isZH ? "🌙 农历冬月廿一" : "Calendar Sync")
                            .font(.system(size: 8.5)).foregroundStyle(Color(red: 1.0, green: 0.72, blue: 0.24))
                    }
                }
                .padding(10)
                .frame(width: 218, alignment: .leading)
                .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }

            illustratedFeatureCard(
                accent: Color(red: 1.0, green: 0.46, blue: 0.26),
                title: isZH ? "番茄专注、系统监控与文件暂存" : "Pomodoro, System Monitor & File Shelf",
                bullets: isZH ? [
                    "番茄钟支持自定义专注/短休时长，倒计时期间可显示在折叠栏，计时完成会弹出灵动提醒横幅与提示音。",
                    "同屏实时监测 Mac 的 CPU、内存与电池百分比，并附带自动本地保存的速记便签。",
                    "把任意文件拖到折叠状态的灵动岛上会自动展开进入「暂存」页，松手即暂存，支持直接拖出或一键隔空投送（AirDrop）。"
                ] : [
                    "Custom focus/break durations, optional collapsed-bar countdown, and completion toast alerts with sound.",
                    "Live CPU, RAM, and battery gauges alongside an auto-saved local scratchpad.",
                    "Drag any file over the collapsed island to auto-open the Shelf, stage files, drag out, or share via AirDrop."
                ]
            ) {
                HStack(spacing: 10) {
                    ZStack {
                        Circle().stroke(Color.white.opacity(0.14), lineWidth: 3.5).frame(width: 40, height: 40)
                        Circle().trim(from: 0, to: 0.72).stroke(Color(red: 1.0, green: 0.46, blue: 0.26), style: StrokeStyle(lineWidth: 3.5, lineCap: .round))
                            .rotationEffect(.degrees(-90)).frame(width: 40, height: 40)
                        Text("18:24").font(.system(size: 9, weight: .bold, design: .rounded)).foregroundStyle(.white)
                    }
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 4) {
                            Text("CPU").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                            Capsule().fill(Color(red: 0.24, green: 0.84, blue: 0.98)).frame(width: 44, height: 4)
                        }
                        HStack(spacing: 4) {
                            Text("RAM").font(.system(size: 8.5, weight: .semibold)).foregroundStyle(.white.opacity(0.6))
                            Capsule().fill(Color(red: 0.72, green: 0.54, blue: 1.0)).frame(width: 56, height: 4)
                        }
                        HStack(spacing: 4) {
                            Image(systemName: "tray.and.arrow.down.fill").font(.system(size: 9)).foregroundStyle(Color(red: 0.62, green: 0.58, blue: 1.0))
                            Text(isZH ? "拖至折叠岛自动暂存" : "Drop on bar to stage").font(.system(size: 8.5, weight: .medium)).foregroundStyle(.white.opacity(0.85))
                        }
                    }
                }
                .padding(10)
                .frame(width: 218, alignment: .leading)
                .background(Color(white: 0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
        }
    }

    private func illustratedFeatureCard<Art: View>(
        accent: Color,
        title: String,
        bullets: [String],
        @ViewBuilder art: () -> Art
    ) -> some View {
        HStack(alignment: .center, spacing: 14) {
            art()
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    Circle().fill(accent).frame(width: 7, height: 7)
                    Text(title).font(.system(size: 13, weight: .semibold))
                }
                ForEach(bullets, id: \.self) { line in
                    HStack(alignment: .top, spacing: 5) {
                        Text("•").foregroundStyle(.secondary)
                        Text(line).font(.system(size: 11.5)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(12)
        .background(MainPalette.fill.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

// MARK: - Tab 3: Illustrated Gestures & Shortcuts Guide

private struct HelpGesturesShortcutsGuide: View {
    let openPane: ((SettingsDestination) -> Void)?
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            // Illustrated gesture cards
            HStack(spacing: 10) {
                gestureCard(
                    symbol: "hand.draw.fill",
                    tint: Color(red: 0.35, green: 0.78, blue: 1.0),
                    title: isZH ? "双指横向轻扫" : "Two-Finger Swipe",
                    detail: isZH ? "在展开的灵动岛面板上双指左右滑动，顺滑切换各个模块（支持在设置中反转方向）。" : "Swipe left/right with two fingers on the expanded panel to switch modules smoothly."
                )
                gestureCard(
                    symbol: "arrow.down.doc.fill",
                    tint: Color(red: 0.62, green: 0.54, blue: 1.0),
                    title: isZH ? "拖拽文件自动展开" : "Drag-to-Open Shelf",
                    detail: isZH ? "从访达拖起文件经过折叠灵动岛时自动展开并切到「暂存」页，松手即完成收纳。" : "Drag files over the collapsed bar to auto-open the File Shelf and drop directly."
                )
                gestureCard(
                    symbol: "pin.fill",
                    tint: Color(red: 1.0, green: 0.62, blue: 0.04),
                    title: isZH ? "固定与自由停靠" : "Pin & Free Move",
                    detail: isZH ? "悬停或点击展开，点固定图标保持常开；自由移动模式下可拖到屏幕任意边缘停靠。" : "Hover or click to open, pin to keep visible, or drag the floating bar to any edge."
                )
            }
            .fixedSize(horizontal: false, vertical: true)

            // Keyboard shortcut keycaps table
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(isZH ? "展开态键盘快捷键" : "Expanded Panel Keyboard Shortcuts")
                        .font(.system(size: 12.5, weight: .semibold))
                    Spacer()
                    if let openPane {
                        Button(isZH ? "调整交互与手势" : "Gesture Settings") {
                            openPane(.page(.position))
                        }
                        .buttonStyle(.link)
                        .font(.system(size: 12))
                    }
                }
                Text(isZH ? "当灵动岛处于展开且未在文本框输入状态时生效：" : "Active while expanded and not typing in a text field:")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)

                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 8) {
                    shortcutRow(keys: ["⌘", "1 ~ 8"], label: isZH ? "一键直达第 1~8 个已启用模块" : "Jump directly to tab 1–8")
                    shortcutRow(keys: ["←", "→"], label: isZH ? "向左 / 向右切换相邻模块" : "Step to previous / next tab")
                    shortcutRow(keys: ["Space"], label: isZH ? "播放 / 暂停当前音乐" : "Play / pause active music")
                    shortcutRow(keys: ["Esc"], label: isZH ? "立即收起展开的灵动岛" : "Close the expanded island")
                }
            }
            .padding(12)
            .background(MainPalette.fill.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        }
    }

    private func gestureCard(symbol: String, tint: Color, title: String, detail: String) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(tint)
                .frame(width: 32, height: 32)
                .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            Text(title).font(.system(size: 12.5, weight: .semibold))
            Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(MainPalette.fill.opacity(0.65), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func shortcutRow(keys: [String], label: String) -> some View {
        HStack(spacing: 8) {
            HStack(spacing: 4) {
                ForEach(keys, id: \.self) { key in
                    Text(key)
                        .font(.system(size: 11, weight: .semibold, design: .rounded))
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(MainPalette.card, in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(MainPalette.cardBorder))
                }
            }
            Text(label)
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(MainPalette.card.opacity(0.55), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}

// MARK: - Collapsed Bar Extended Widgets Legend

private struct HelpCollapsedWidgetsLegend: View {
    let openPane: ((SettingsDestination) -> Void)?
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: "sparkles")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color(red: 0.35, green: 0.84, blue: 1.0))
                .frame(width: 26, height: 26)
                .background(Color(red: 0.35, green: 0.84, blue: 1.0).opacity(0.14), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            VStack(alignment: .leading, spacing: 2) {
                Text(isZH ? "折叠栏扩展组件" : "Collapsed Bar Extended Badges")
                    .font(.system(size: 12, weight: .semibold))
                Text(isZH ? "左侧支持实时滚动歌词与番茄钟倒计时，右侧支持实时天气温度；均可在「布局 → 折叠栏」直接开关。" : "Supports live lyrics and focus timer on the left and live weather on the right—toggle them in Layout → Collapsed Bar.")
                    .font(.system(size: 11.5))
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 8)
            if let openPane {
                Button(isZH ? "去配置" : "Configure") {
                    openPane(.editor(.collapsedBar))
                }
                .buttonStyle(.main)
            }
        }
        .padding(11)
        .background(MainPalette.fill.opacity(0.65), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// The collapsed bar hanging from the menu bar: a badge and a value.
private struct BarMark: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 16
            var bar = Path(roundedRect: CGRect(x: 1.5 * unit, y: 3.5 * unit, width: 13 * unit, height: 6.5 * unit),
                           cornerRadii: .init(bottomLeading: 2.5 * unit, bottomTrailing: 2.5 * unit))
            bar.closeSubpath()
            context.stroke(bar, with: .foreground, style: StrokeStyle(lineWidth: 1.5 * unit, lineJoin: .round))
            context.fill(Path(ellipseIn: CGRect(x: 3.5 * unit, y: 5.5 * unit, width: 2.2 * unit, height: 2.2 * unit)), with: .foreground)
            var value = Path()
            value.move(to: CGPoint(x: 9 * unit, y: 6.6 * unit))
            value.addLine(to: CGPoint(x: 12 * unit, y: 6.6 * unit))
            context.stroke(value, with: .foreground, style: StrokeStyle(lineWidth: 1.4 * unit, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// A task line: its round icon and two lines of text.
private struct TaskMark: View {
    var body: some View {
        Canvas { context, size in
            let unit = size.width / 16
            context.stroke(Path(ellipseIn: CGRect(x: 1.5 * unit, y: 5 * unit, width: 6 * unit, height: 6 * unit)),
                           with: .foreground, lineWidth: 1.5 * unit)
            var lines = Path()
            lines.move(to: CGPoint(x: 9.5 * unit, y: 6 * unit)); lines.addLine(to: CGPoint(x: 14.5 * unit, y: 6 * unit))
            lines.move(to: CGPoint(x: 9.5 * unit, y: 10 * unit)); lines.addLine(to: CGPoint(x: 12.9 * unit, y: 10 * unit))
            context.stroke(lines, with: .foreground, style: StrokeStyle(lineWidth: 1.5 * unit, lineCap: .round))
        }
        .accessibilityHidden(true)
    }
}

/// A way into more help: a symbol, a title and what it opens, on one low tile.
private struct QuickTile: View {
    let symbol: String
    let title: String
    let detail: String
    let action: () -> Void
    @State private var hovering = false

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)
        Button(action: action) {
            HStack(spacing: 10) {
                FeatureSymbol(symbol: symbol, size: 26)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(size: 13, weight: .semibold))
                    Text(detail).font(.system(size: 11)).foregroundStyle(.secondary).lineLimit(2)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 52, maxHeight: .infinity, alignment: .leading)
            .mainCardSurface(radius: 12)
            .overlay(shape.fill(Color.primary.opacity(hovering ? 0.035 : 0)))
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .onHover { hovering = $0 }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityHint(detail)
        .accessibilityAddTraits(.isButton)
    }
}
