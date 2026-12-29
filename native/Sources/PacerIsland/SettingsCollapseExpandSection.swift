import PacerCore
import SwiftUI

enum CollapseExpandRow: String, CaseIterable {
    case hide = "show_expand.hide"
    case expand = "main.panel.expand"
    case popups = "show_expand.popups"

    /// Settings keeps pop-ups with the other alerts; the welcome guide shows
    /// them beside the island's own choices. Menu Bar mode has neither of those.
    static func shown(menuBar: Bool, welcome: Bool = false) -> [Self] {
        allCases.filter { $0 == .popups ? welcome : !menuBar }
    }
}

/// Position & Expand's lower half: how the island hides and opens, with a
/// preview. Menu Bar mode has neither, so the page leaves it out there.
struct SettingsCollapseExpandSection: View {
    @ObservedObject var model: IslandModel
    let attachesHere: Bool
    /// The top centre, or a moved island resting against a screen edge.
    private var canHide: Bool { IslandHiddenGeometry.canHide(attached: attachesHere, edge: model.dockedEdge) }
    private var isZH: Bool { L10n.language == .simplifiedChinese }

    var body: some View {
        MainCard(title: L10n.text("show_expand.collapse_expand")) {
            ForEach(CollapseExpandRow.shown(menuBar: false), id: \.self) { row in
                CollapseExpandControl(model: model, row: row, canHide: canHide)
            }
        }
        CollapseExpandPreview(settings: .init(hideMode: model.islandHideMode, canHide: canHide,
            notch: model.atHardwareNotch ? model.screenNotchSize : .zero,
            alerts: model.islandAlertPopups, expandMode: model.expandMode,
            hasWidgets: model.hasAnyWidgetEnabled), appearance: model.appearance)
        if model.hasAnyWidgetEnabled {
            MainCard(
                title: isZH ? "展开交互与手势" : "Expanded Gestures & Shortcuts",
                footer: isZH
                    ? "展开后保持折叠栏原始宽度不变，下方以宽景面板展示；支持 ⌘1~⌘8 跳转模块、← / → 左右切换、Space 播放/暂停音乐。"
                    : "The top bar keeps its collapsed width while the expanded deck widens below. Shortcuts: ⌘1–⌘8 switch tabs, ← / → step tabs, Space toggles music."
            ) {
                CardToggle(
                    title: isZH ? "触控板双指横向滑动切换模块" : "Two-finger swipe to switch tabs",
                    detail: isZH ? "在展开后的灵动岛上双指左右滑动即可平滑切页" : "Swipe horizontally with two fingers on the expanded panel",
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
                    detail: isZH ? "收起后再次展开时回到上次查看的标签页" : "Reopen on the last active tab instead of Home",
                    isOn: $model.rememberLastPanelTab
                )
            }
        }
    }
}

struct CollapseExpandControl: View {
    @ObservedObject var model: IslandModel
    let row: CollapseExpandRow
    let canHide: Bool

    var body: some View {
        let title = L10n.text(row.rawValue)
        switch row {
        case .hide:
            CardRow(title: title, detail: canHide ? nil : L10n.text("show_expand.island_only"),
                    info: L10n.text("show_expand.hide_info")) {
                MainSegmented(options: IslandHideMode.allCases.map { ($0, L10n.text("show_expand." + $0.rawValue)) },
                              selection: $model.islandHideMode, label: title)
                    .disabled(!canHide)
            }
        case .expand:
            CardRow(title: title) {
                MainSegmented(options: IslandExpandMode.allCases.map { ($0, L10n.text("main.panel.expand." + $0.rawValue)) },
                              selection: $model.expandMode, label: title)
            }
        case .popups:
            CardToggle(title: title, info: L10n.text("show_expand.popups_info"),
                       isOn: $model.islandAlertPopups)
        }
    }
}
