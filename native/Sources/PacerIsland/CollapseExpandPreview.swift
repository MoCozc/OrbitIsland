import PacerCore
import SwiftUI

/// Samples the same island springs at fixed times so a skipped frame cannot change the scene.
enum CollapseExpandTimeline {
    static let size = CGSize(width: 640, height: 190)
    static let period: TimeInterval = 8
    static let bar = centered(CGSize(width: 300, height: 32))
    private static let classicPanel = centered(CGSize(width: 404, height: 174))
    private static let panoramicPanel = centered(CGSize(width: 536, height: 154))
    private static let alert = centered(IslandAlertMotion.size())

    struct Settings {
        let hideMode: IslandHideMode
        let canHide: Bool
        let notch: CGSize
        let alerts: Bool
        let expandMode: IslandExpandMode
        var hasWidgets: Bool = false

        var housing: CGSize {
            guard notch.height > 0 else { return .zero }
            return CGSize(width: notch.width > 0 ? notch.width : 180, height: min(notch.height, bar.height))
        }
    }

    struct Frame {
        let island: IslandTransition.Sample
        var pointer: CGPoint? = nil
        var clickPulse: Double? = nil
    }

    static func centered(_ size: CGSize) -> CGRect {
        CGRect(x: (Self.size.width - size.width) / 2, y: Self.size.height - size.height, width: size.width, height: size.height)
    }

    static func frame(at elapsed: TimeInterval, settings: Settings, reduceMotion: Bool = false) -> Frame {
        let time = elapsed.truncatingRemainder(dividingBy: period)
        let housing = settings.housing
        let cameraFrame = housing == .zero ? nil : centered(housing)
        let camera = cameraFrame != nil
        let hidden = settings.canHide && settings.hideMode != .never
        let rest: IslandMotion.Rest = hidden ? .hidden : .bar
        let hiddenFrame = hidden ? IslandHiddenGeometry.frame(bar: bar, edge: nil, camera: cameraFrame, feedback: false) : nil
        let restFrame = hiddenFrame ?? bar
        let resting = IslandTransition.Sample.resting(at: restFrame, rest: rest, hasBlackHeader: camera)
        let alerting = IslandTransition.Sample.resting(at: alert, rest: .alert, hasBlackHeader: camera, reduceMotion: reduceMotion)
        if reduceMotion { return Frame(island: settings.alerts ? alerting : resting) }

        let panel = settings.hasWidgets ? Self.panoramicPanel : Self.classicPanel
        var island = resting
        switch time {
        case 1.2..<3.6 where settings.alerts:
            var motion = IslandTransition(from: resting, to: alert, rest: .alert, hasBlackHeader: camera, start: 1.2)
            island = motion.sample(at: time)
        case 3.6..<4.0 where settings.alerts:
            var motion = IslandTransition(from: alerting, to: restFrame, rest: rest, hasBlackHeader: camera, start: 3.6)
            island = motion.sample(at: time)
        case 4.8..<7.0:
            var motion = IslandTransition(from: resting, to: panel, rest: .panel, hasBlackHeader: camera, start: 4.8)
            island = motion.sample(at: time)
        case 7.0..<7.4:
            let open = IslandTransition.Sample.resting(at: panel, rest: .panel, hasBlackHeader: camera)
            var motion = IslandTransition(from: open, to: restFrame, rest: rest, hasBlackHeader: camera, start: 7.0)
            // Allow the black backing to return inside the close window and seed its fade at a fixed frame.
            let springTime = 7.0 + (time - 7.0) * 1.25
            if camera && !hidden && springTime >= 7.33 { _ = motion.sample(at: 7.33) }
            island = motion.sample(at: springTime)
        default: break
        }

        guard (4.0..<7.0).contains(time) else { return Frame(island: island) }
        let away = CGPoint(x: size.width * 0.82, y: size.height)
        let over = hidden && !camera ? CGPoint(x: size.width / 2 + 12, y: restFrame.height / 2)
            : CGPoint(x: size.width / 2 + 40, y: 8)
        let reach = WelcomeScreen.ease((time - 4.0) / 0.6) * (1 - WelcomeScreen.ease((time - 6.6) / 0.4))
        let pointer = CGPoint(x: away.x + (over.x - away.x) * reach, y: away.y + (over.y - away.y) * reach)
        let pulse = settings.expandMode == .click && (4.7..<5.0).contains(time) ? (time - 4.7) / 0.3 : nil
        return Frame(island: island, pointer: pointer, clickPulse: pulse)
    }
}

struct CollapseExpandPreview: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var start = Date.now
    @State private var loopSettings: CollapseExpandTimeline.Settings?
    let settings: CollapseExpandTimeline.Settings
    let appearance: IslandAppearance
    private static let size = CollapseExpandTimeline.size

    var body: some View {
        Color.clear.aspectRatio(Self.size.width / Self.size.height, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    let scale = proxy.size.width / Self.size.width
                    TimelineView(.animation(minimumInterval: nil, paused: reduceMotion)) { context in
                        let elapsed = max(0, context.date.timeIntervalSince(start))
                        let current = reduceMotion ? settings : loopSettings ?? settings
                        scene(CollapseExpandTimeline.frame(at: elapsed, settings: current, reduceMotion: reduceMotion), settings: current)
                            .scaleEffect(scale, anchor: .topLeading)
                            .frame(width: proxy.size.width, height: proxy.size.height, alignment: .topLeading)
                            .onChange(of: Int(elapsed / CollapseExpandTimeline.period), initial: true) { loopSettings = settings }
                    }
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private func scene(_ sample: CollapseExpandTimeline.Frame, settings: CollapseExpandTimeline.Settings) -> some View {
        let housing = settings.housing
        return ZStack(alignment: .topLeading) {
            WelcomeScreen.desk(size: Self.size)
            island(sample.island, settings: settings)
            if housing != .zero {
                // The physical notch occludes every window.
                Rectangle().fill(.black).frame(width: housing.width, height: housing.height)
                    .offset(x: (Self.size.width - housing.width) / 2)
            }
            if let point = sample.pointer {
                if let pulse = sample.clickPulse {
                    let diameter = 10 + 26 * WelcomeScreen.ease(pulse)
                    Circle().strokeBorder(.white, lineWidth: 2).opacity(0.9 * (1 - pulse))
                        .frame(width: diameter, height: diameter)
                        .offset(x: point.x - diameter / 2, y: point.y - diameter / 2)
                }
                WelcomePointer().frame(width: 26, height: 42).offset(x: point.x, y: point.y)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height, alignment: .topLeading)
    }

    private func island(_ sample: IslandTransition.Sample, settings: CollapseExpandTimeline.Settings) -> some View {
        let camera = settings.housing != .zero
        let palette = PacerPalette(isLight: appearance.isLight && sample.blackOpacity < 0.5)
        let frame = sample.frame
        return Color.clear.frame(width: frame.width, height: frame.height)
            .overlay(alignment: .top) {
                if sample.header > 0, (settings.hasWidgets || sample.content < 1) {
                    HStack(spacing: 6) {
                        HStack(spacing: 4) {
                            Circle().fill(Color(red: 0.35, green: 0.84, blue: 1.0).opacity(0.85)).frame(width: 6, height: 6)
                            Capsule().fill(palette.overlay(0.55)).frame(width: settings.hasWidgets ? 42 : 26, height: 5)
                        }
                        Spacer(minLength: 0)
                        HStack(spacing: 5) {
                            if settings.hasWidgets {
                                Capsule().fill(Color(red: 1.0, green: 0.76, blue: 0.28).opacity(0.75)).frame(width: 18, height: 5)
                            }
                            Capsule().fill(palette.overlay(0.38)).frame(width: 30, height: 5)
                        }
                    }
                    .padding(.horizontal, 14)
                    .frame(width: CollapseExpandTimeline.bar.width, height: CollapseExpandTimeline.bar.height)
                    .blur(radius: sample.alert?.headerBlur ?? 0)
                    .opacity(settings.hasWidgets ? sample.header : sample.header * (1 - sample.content))
                }
                if sample.content > 0 {
                    if settings.hasWidgets {
                        PanoramicPreviewPanelContent(light: palette.isLight)
                            .frame(width: 512, height: 112)
                            .padding(.top, CollapseExpandTimeline.bar.height + 2)
                            .opacity(sample.content)
                    } else {
                        WelcomePanelContent(light: palette.isLight)
                            .fixedSize()
                            .scaleEffect(0.75, anchor: .top)
                            .opacity(sample.content)
                    }
                }
                if let face = sample.alert, let alert = Self.sampleAlert {
                    IslandAlertView(alert: alert, face: face, notch: settings.housing,
                                    light: appearance.alertMaterial(camera: camera).isLight, open: {})
                }
            }
            .modifier(IslandSurface(appearance: appearance, attached: settings.canHide, expanded: false,
                                    progress: sample.expansion, notchBlack: sample.blackOpacity, motion: sample, camera: camera))
            .offset(x: frame.minX, y: Self.size.height - frame.maxY)
    }

    static let sampleAlert: IslandAlert? = {
        let now = Date(timeIntervalSinceReferenceDate: 0)
        let task = DemoScenario.collapseExpandAlertTask(at: now)
        let row = ActivityTaskRowPresentation(activity: task, unread: true, at: now)
        let notice = IslandNotice(id: task.id, kind: .completed, title: "", detail: "", taskActivityID: task.id)
        guard let item = IslandAlert.Item(notice: notice, rows: [row], requests: []) else { return nil }
        return IslandAlert(arrivals: [item])
    }()
}

/// Miniature Nook X panoramic home layout matching the actual wide-and-short expanded island.
private struct PanoramicPreviewPanelContent: View {
    let light: Bool

    private var primary: Color { light ? Color(white: 0.12) : Color(white: 0.94) }
    private var secondary: Color { light ? Color(white: 0.42) : Color(white: 0.56) }
    private var hairline: Color { light ? Color.black.opacity(0.09) : Color.white.opacity(0.10) }

    var body: some View {
        VStack(spacing: 8) {
            // Top tab chrome row
            HStack(spacing: 10) {
                Capsule()
                    .fill(light ? Color.black.opacity(0.10) : Color.white.opacity(0.16))
                    .frame(width: 48, height: 14)
                    .overlay(Text(L10n.language == .simplifiedChinese ? "环屿" : "Orbit").font(.system(size: 7.5, weight: .bold)).foregroundStyle(primary))
                ForEach(["sparkles", "music.note", "cloud.sun.fill", "calendar", "checklist", "timer", "tray.and.arrow.down"], id: \.self) { sym in
                    Image(systemName: sym)
                        .font(.system(size: 8, weight: .medium))
                        .foregroundStyle(secondary)
                }
                Spacer(minLength: 0)
                Image(systemName: "gearshape")
                    .font(.system(size: 8))
                    .foregroundStyle(secondary)
            }
            .padding(.horizontal, 6)

            // 4-zone Nook X Home Stage
            HStack(spacing: 10) {
                // Clock + Weather
                VStack(alignment: .leading, spacing: 3) {
                    Text("晴 23°").font(.system(size: 7, weight: .semibold)).foregroundStyle(Color(red: 0.96, green: 0.62, blue: 0.62))
                    HStack(spacing: 0) {
                        Text("12").foregroundStyle(primary)
                        Text(":00").foregroundStyle(Color(red: 1.0, green: 0.62, blue: 0.04))
                    }
                    .font(.system(size: 16, weight: .bold, design: .rounded))
                    Text("▾14° ▴24°").font(.system(size: 6.5, weight: .semibold)).foregroundStyle(Color(red: 0.35, green: 0.78, blue: 0.98))
                }
                .frame(width: 68, alignment: .leading)

                Rectangle().fill(hairline).frame(width: 1, height: 64)

                // Dot-matrix calendar
                VStack(spacing: 3) {
                    ForEach(0..<4, id: \.self) { row in
                        HStack(spacing: 3) {
                            ForEach(0..<7, id: \.self) { col in
                                RoundedRectangle(cornerRadius: 1.5)
                                    .fill(row == 2 && col == 2 ? Color(red: 1.0, green: 0.62, blue: 0.04) : Color(red: 0.13, green: 0.77, blue: 0.37).opacity(row == 3 && col > 4 ? 0.25 : 0.85))
                                    .frame(width: 6, height: 6)
                            }
                        }
                    }
                }
                .frame(width: 64)

                Rectangle().fill(hairline).frame(width: 1, height: 64)

                // Hero Codex Pacer AI Tasks + Quotas
                VStack(alignment: .leading, spacing: 5) {
                    HStack(spacing: 5) {
                        Circle().stroke(Color(red: 0.35, green: 0.84, blue: 1.0), lineWidth: 2).frame(width: 11, height: 11)
                        Capsule().fill(primary.opacity(0.65)).frame(width: 96, height: 4.5)
                        Spacer(minLength: 0)
                        Capsule().fill(Color(red: 0.35, green: 0.84, blue: 1.0).opacity(0.45)).frame(width: 24, height: 4.5)
                    }
                    HStack(spacing: 5) {
                        Circle().stroke(Color(red: 0.92, green: 0.56, blue: 0.36), lineWidth: 2).frame(width: 11, height: 11)
                        Capsule().fill(secondary.opacity(0.55)).frame(width: 78, height: 4)
                    }
                    HStack(spacing: 6) {
                        ForEach(0..<3, id: \.self) { idx in
                            RoundedRectangle(cornerRadius: 4)
                                .fill(light ? Color.black.opacity(0.06) : Color.white.opacity(0.08))
                                .frame(height: 16)
                                .overlay(
                                    HStack(spacing: 4) {
                                        Circle()
                                            .stroke(idx == 0 ? Color(red: 0.35, green: 0.84, blue: 1.0) : idx == 1 ? Color(red: 0.92, green: 0.56, blue: 0.36) : Color(red: 0.45, green: 0.60, blue: 1.0), lineWidth: 1.8)
                                            .frame(width: 8, height: 8)
                                        Capsule().fill(primary.opacity(0.45)).frame(width: 20, height: 3.5)
                                    }
                                )
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Rectangle().fill(hairline).frame(width: 1, height: 64)

                // Mini Music
                HStack(spacing: 6) {
                    RoundedRectangle(cornerRadius: 7)
                        .fill(LinearGradient(colors: [Color(red: 0.96, green: 0.27, blue: 0.34), Color(red: 0.42, green: 0.30, blue: 0.88)], startPoint: .topLeading, endPoint: .bottomTrailing))
                        .frame(width: 38, height: 38)
                        .overlay(Image(systemName: "music.note").font(.system(size: 13, weight: .semibold)).foregroundStyle(.white))
                    VStack(alignment: .leading, spacing: 4) {
                        Capsule().fill(primary.opacity(0.75)).frame(width: 44, height: 4.5)
                        Capsule().fill(secondary.opacity(0.55)).frame(width: 32, height: 3.5)
                        HStack(spacing: 5) {
                            Image(systemName: "backward.fill")
                            Image(systemName: "pause.fill")
                            Image(systemName: "forward.fill")
                        }
                        .font(.system(size: 7))
                        .foregroundStyle(primary.opacity(0.8))
                    }
                }
                .frame(width: 102, alignment: .leading)
            }
            .padding(.horizontal, 8)
        }
    }
}
