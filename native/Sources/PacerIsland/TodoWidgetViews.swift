import PacerCore
import SwiftUI

// MARK: - Overview Bento Tile

/// Compact rounded glass tile for the Overview Bento deck (~76pt tall).
/// Shows the open count and up to 2 open items with direct quick-check buttons.
struct TodoOverviewTile: View {
    @ObservedObject var store: TodoStore
    let openDetail: () -> Void

    @State private var hovered = false

    private static let emerald = Color(red: 0.20, green: 0.78, blue: 0.44)

    private var topOpenItems: [TodoItem] {
        Array(
            store.items
                .filter { !$0.isCompleted }
                .sorted { $0.createdAt > $1.createdAt }
                .prefix(2)
        )
    }

    var body: some View {
        let isLight = PacerPalette.light
        let openItems = topOpenItems

        VStack(alignment: .leading, spacing: 5) {
            // Header row (opens Todo detail)
            Button(action: openDetail) {
                HStack(spacing: 5) {
                    Image(systemName: "checklist")
                        .font(.system(size: 11, weight: .semibold))
                        .foregroundStyle(isLight ? Color(red: 0.10, green: 0.58, blue: 0.30) : Self.emerald)

                    Text(L10n.text("widgets.todo.title"))
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundStyle(PacerPalette.primary)
                        .lineLimit(1)

                    if store.openCount > 0 {
                        Text("\(store.openCount)")
                            .font(.system(size: 9.5, weight: .bold))
                            .monospacedDigit()
                            .foregroundStyle(isLight ? Color(red: 0.08, green: 0.52, blue: 0.26) : Self.emerald)
                            .padding(.horizontal, 5)
                            .frame(height: 14)
                            .background(
                                Self.emerald.opacity(isLight ? 0.14 : 0.20),
                                in: Capsule()
                            )
                    }

                    Spacer(minLength: 2)

                    Image(systemName: "chevron.right")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(PacerPalette.tertiary)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            // Top 2 open items or quick prompt
            if openItems.isEmpty {
                Button(action: openDetail) {
                    HStack(spacing: 5) {
                        Image(systemName: "plus.circle.fill")
                            .font(.system(size: 11.5))
                            .foregroundStyle(Self.emerald.opacity(0.85))
                        Text(L10n.text("widgets.todo.tap_to_add"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(PacerPalette.secondary)
                            .lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                VStack(alignment: .leading, spacing: 4) {
                    ForEach(openItems) { item in
                        HStack(spacing: 5.5) {
                            Button {
                                withAnimation(.spring(response: 0.26, dampingFraction: 0.78)) {
                                    store.toggle(item.id)
                                }
                            } label: {
                                Image(systemName: "circle")
                                    .font(.system(size: 11, weight: .medium))
                                    .foregroundStyle(PacerPalette.secondary)
                                    .frame(width: 14, height: 14)
                                    .contentShape(Circle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel(L10n.text("widgets.todo.mark_done"))

                            Button(action: openDetail) {
                                Text(item.title)
                                    .font(.system(size: 10.5, weight: .medium))
                                    .foregroundStyle(PacerPalette.primary)
                                    .lineLimit(1)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .frame(maxHeight: .infinity, alignment: .top)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(PacerPalette.overlay(isLight ? (hovered ? 0.065 : 0.045) : (hovered ? 0.085 : 0.055)))
                .overlay {
                    LinearGradient(
                        colors: [
                            Self.emerald.opacity(isLight ? 0.09 : 0.14),
                            Color.teal.opacity(isLight ? 0.04 : 0.07),
                            .clear
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 13, style: .continuous))
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 13, style: .continuous)
                        .strokeBorder(PacerPalette.overlay(hovered ? 0.18 : 0.10), lineWidth: 0.75)
                )
        }
        .onHover { hovered = $0 }
    }
}

// MARK: - Panoramic 2-Column Todo Workspace

private enum TodoFilter: String, CaseIterable, Identifiable, Sendable {
    case all
    case open
    case done

    var id: String { rawValue }

    var label: String {
        switch self {
        case .all: L10n.text("widgets.todo.filter.all")
        case .open: L10n.text("widgets.todo.filter.open")
        case .done: L10n.text("widgets.todo.filter.done")
        }
    }
}

/// Wide panoramic Nook X Todo workspace (720pt wide × ~168pt short):
/// 2-column horizontal layout with a 244pt left control column, whisper-light 1pt gradient hairline,
/// and a flexible ~415pt right scrollable checklist capped at 154pt height.
struct TodoDetailView: View {
    @ObservedObject var store: TodoStore
    var onFocusText: () -> Void
    var onEditingChanged: (Bool) -> Void

    @State private var draftTitle = ""
    @State private var filter: TodoFilter = .all
    @State private var clearHovered = false
    @State private var hoveredFilter: TodoFilter?
    @FocusState private var addFieldFocused: Bool
    @Namespace private var filterNamespace
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let emeraldDark = Color(red: 0.20, green: 0.80, blue: 0.46)
    private static let emeraldLight = Color(red: 0.09, green: 0.57, blue: 0.29)

    private func emeraldAccent(isLight: Bool) -> Color {
        isLight ? Self.emeraldLight : Self.emeraldDark
    }

    private var filteredItems: [TodoItem] {
        let open = store.items.filter { !$0.isCompleted }.sorted { $0.createdAt > $1.createdAt }
        let done = store.items.filter(\.isCompleted).sorted { ($0.completedAt ?? $0.createdAt) > ($1.completedAt ?? $1.createdAt) }
        switch filter {
        case .all: return open + done
        case .open: return open
        case .done: return done
        }
    }

    var body: some View {
        let isLight = PacerPalette.light
        let items = filteredItems

        HStack(alignment: .top, spacing: 14) {
            leftControlColumn(isLight: isLight)
                .frame(width: 244, height: 154, alignment: .topLeading)

            verticalHairlineDivider(isLight: isLight)

            rightTaskListColumn(items: items, isLight: isLight)
                .frame(maxWidth: .infinity)
                .frame(height: 154, alignment: .top)
        }
        .padding(.vertical, 7)
        .padding(.horizontal, IslandMetrics.rowInset)
        .onDisappear {
            if addFieldFocused {
                onEditingChanged(false)
            }
        }
    }

    private func verticalHairlineDivider(isLight: Bool) -> some View {
        Rectangle()
            .fill(
                LinearGradient(
                    colors: [
                        .clear,
                        PacerPalette.hairline.opacity(isLight ? 0.90 : 1.0),
                        PacerPalette.hairline.opacity(isLight ? 0.90 : 1.0),
                        .clear
                    ],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .frame(width: 1, height: 142)
            .padding(.vertical, 6)
    }

    // MARK: Left Column (244pt) — Hero Progress Summary, Quick-Add Capsule & Filter Pills

    private func leftControlColumn(isLight: Bool) -> some View {
        let emerald = emeraldAccent(isLight: isLight)
        let canSubmit = !draftTitle.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        let totalCount = store.items.count
        let progress = totalCount > 0 ? Double(store.completedCount) / Double(totalCount) : 0
        let isAllDone = totalCount > 0 && store.completedCount == totalCount

        return VStack(alignment: .leading, spacing: 0) {
            // Hero Progress Summary: 34×34 animated ring + 24pt rounded tabular open count + Clear Done
            HStack(alignment: .center, spacing: 10) {
                ZStack {
                    Circle()
                        .stroke(
                            PacerPalette.overlay(isLight ? 0.085 : 0.11),
                            lineWidth: 3.0
                        )

                    if totalCount > 0 {
                        Circle()
                            .trim(from: 0, to: progress)
                            .stroke(
                                LinearGradient(
                                    colors: [
                                        emerald,
                                        isLight
                                            ? Color(red: 0.06, green: 0.65, blue: 0.42)
                                            : Color(red: 0.30, green: 0.88, blue: 0.62)
                                    ],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                ),
                                style: StrokeStyle(lineWidth: 3.0, lineCap: .round)
                            )
                            .rotationEffect(.degrees(-90))
                            .shadow(
                                color: emerald.opacity(isAllDone ? (isLight ? 0.24 : 0.42) : (isLight ? 0.10 : 0.20)),
                                radius: isAllDone ? 4 : 2
                            )
                            .animation(reduceMotion ? nil : .spring(response: 0.42, dampingFraction: 0.82), value: progress)
                    }

                    if isAllDone {
                        Image(systemName: "checkmark")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundStyle(emerald)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.65).combined(with: .opacity))
                    } else if totalCount > 0 {
                        Text("\(store.completedCount)/\(totalCount)")
                            .font(.system(size: 8.5, weight: .semibold, design: .rounded))
                            .monospacedDigit()
                            .foregroundStyle(PacerPalette.secondary)
                            .minimumScaleFactor(0.65)
                            .lineLimit(1)
                            .padding(.horizontal, 4)
                    } else {
                        Image(systemName: "checklist")
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundStyle(PacerPalette.tertiary)
                    }
                }
                .frame(width: 34, height: 34)

                HStack(alignment: .firstTextBaseline, spacing: 5) {
                    Text("\(store.openCount)")
                        .font(.system(size: 24, weight: .bold, design: .rounded))
                        .monospacedDigit()
                        .foregroundStyle(PacerPalette.primary)
                        .contentTransition(.numericText())
                        .animation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82), value: store.openCount)

                    Text(L10n.language == .simplifiedChinese ? "项待办" : "open")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(PacerPalette.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                if store.completedCount > 0 {
                    Button {
                        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.18)) {
                            store.clearCompleted()
                        }
                    } label: {
                        Text(L10n.text("widgets.todo.clear_done"))
                            .font(.system(size: 10.5, weight: .medium))
                            .foregroundStyle(clearHovered ? PacerPalette.primary : PacerPalette.tertiary)
                            .lineLimit(1)
                            .padding(.horizontal, 7)
                            .frame(height: 22)
                            .background(
                                Capsule(style: .continuous)
                                    .fill(clearHovered ? PacerPalette.hover : .clear)
                            )
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .fixedSize(horizontal: true, vertical: false)
                    .onHover { clearHovered = $0 }
                    .transition(.opacity)
                }
            }
            .frame(height: 38)

            Spacer(minLength: 10)

            // Sleek Quick-Add Capsule
            HStack(spacing: 6) {
                TextField(L10n.text("widgets.todo.placeholder"), text: $draftTitle)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
                    .foregroundStyle(PacerPalette.primary)
                    .focused($addFieldFocused)
                    .onSubmit(submitDraft)
                    .onTapGesture {
                        onFocusText()
                        addFieldFocused = true
                    }

                Button(action: submitDraft) {
                    Image(systemName: "plus")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(canSubmit ? .white : PacerPalette.tertiary)
                        .frame(width: 24, height: 24)
                        .background(
                            Circle()
                                .fill(
                                    canSubmit
                                        ? emerald
                                        : PacerPalette.overlay(isLight ? 0.065 : 0.085)
                                )
                                .shadow(
                                    color: canSubmit ? emerald.opacity(isLight ? 0.24 : 0.36) : .clear,
                                    radius: 4,
                                    x: 0,
                                    y: 1
                                )
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .disabled(!canSubmit)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: canSubmit)
                .accessibilityLabel(L10n.text("widgets.todo.add"))
                .help(L10n.text("widgets.todo.add"))
            }
            .padding(.leading, 12)
            .padding(.trailing, 4)
            .padding(.vertical, 4)
            .background(
                Capsule(style: .continuous)
                    .fill(PacerPalette.overlay(isLight ? 0.045 : 0.065))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(
                        addFieldFocused
                            ? emerald.opacity(isLight ? 0.55 : 0.65)
                            : PacerPalette.overlay(isLight ? 0.10 : 0.12),
                        lineWidth: addFieldFocused ? 1.15 : 0.75
                    )
            )
            .shadow(
                color: addFieldFocused ? emerald.opacity(isLight ? 0.12 : 0.18) : .clear,
                radius: 5,
                x: 0,
                y: 0
            )
            .animation(reduceMotion ? nil : .easeInOut(duration: 0.16), value: addFieldFocused)
            .onChange(of: addFieldFocused) { _, focused in
                onEditingChanged(focused)
                if focused { onFocusText() }
            }

            Spacer(minLength: 10)

            // Refined Segmented Filter Capsule
            HStack(spacing: 2) {
                ForEach(TodoFilter.allCases) { option in
                    let active = filter == option
                    let isHovered = hoveredFilter == option

                    Button {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                            filter = option
                        }
                    } label: {
                        Text(option.label)
                            .font(.system(size: 11, weight: active ? .semibold : .medium))
                            .foregroundStyle(
                                active
                                    ? PacerPalette.primary
                                    : (isHovered ? PacerPalette.primary.opacity(0.85) : PacerPalette.secondary)
                            )
                            .lineLimit(1)
                            .frame(maxWidth: .infinity)
                            .frame(height: 24)
                            .background {
                                if active {
                                    Capsule(style: .continuous)
                                        .fill(
                                            isLight
                                                ? Color.white.opacity(0.92)
                                                : Color.white.opacity(0.15)
                                        )
                                        .overlay(
                                            Capsule(style: .continuous)
                                                .strokeBorder(
                                                    isLight
                                                        ? Color.black.opacity(0.04)
                                                        : Color.white.opacity(0.13),
                                                    lineWidth: 0.5
                                                )
                                        )
                                        .shadow(
                                            color: isLight
                                                ? Color.black.opacity(0.07)
                                                : Color.black.opacity(0.22),
                                            radius: 2.5,
                                            x: 0,
                                            y: 1
                                        )
                                        .matchedGeometryEffect(id: "todoFilterActivePill", in: filterNamespace)
                                }
                            }
                            .contentShape(Capsule())
                    }
                    .buttonStyle(.plain)
                    .onHover { hovering in
                        hoveredFilter = hovering ? option : (hoveredFilter == option ? nil : hoveredFilter)
                    }
                }
            }
            .padding(2.5)
            .background(
                Capsule(style: .continuous)
                    .fill(PacerPalette.overlay(isLight ? 0.045 : 0.055))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(PacerPalette.overlay(isLight ? 0.07 : 0.08), lineWidth: 0.5)
            )
        }
        .padding(.vertical, 3)
    }

    // MARK: Right Column (~415pt) — Borderless Checklist Stage (154pt max height)

    @ViewBuilder
    private func rightTaskListColumn(items: [TodoItem], isLight: Bool) -> some View {
        if items.isEmpty {
            emptyStateView(isLight: isLight)
                .frame(maxWidth: .infinity, maxHeight: 154)
        } else {
            ScrollView(.vertical) {
                VStack(alignment: .leading, spacing: 2) {
                    ForEach(items) { item in
                        TodoRowView(
                            item: item,
                            onToggle: {
                                withAnimation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.78)) {
                                    store.toggle(item.id)
                                }
                            },
                            onRename: { newTitle in
                                store.update(item.id, title: newTitle)
                            },
                            onDelete: {
                                withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.16)) {
                                    store.delete(item.id)
                                }
                            },
                            onFocusText: onFocusText,
                            onEditingChanged: onEditingChanged
                        )
                    }
                }
                .padding(.trailing, 4)
            }
            .frame(maxWidth: .infinity, maxHeight: 154)
            .scrollIndicators(.automatic)
        }
    }

    private func emptyStateView(isLight: Bool) -> some View {
        let emerald = emeraldAccent(isLight: isLight)
        let isZh = L10n.language == .simplifiedChinese

        let iconName: String
        let message: String
        switch filter {
        case .all:
            iconName = "checklist"
            message = L10n.text("widgets.todo.empty")
        case .open:
            if store.completedCount > 0 {
                iconName = "checkmark.circle"
                message = isZh ? "全部待办已完成" : "All caught up"
            } else {
                iconName = "checklist"
                message = L10n.text("widgets.todo.empty")
            }
        case .done:
            iconName = "checkmark.circle"
            message = isZh ? "暂无已完成事项" : "No completed items yet"
        }

        return VStack(spacing: 7) {
            ZStack {
                Circle()
                    .fill(emerald.opacity(isLight ? 0.08 : 0.12))
                    .frame(width: 34, height: 34)
                Image(systemName: iconName)
                    .font(.system(size: 16, weight: .medium))
                    .foregroundStyle(emerald.opacity(0.75))
            }
            Text(message)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(PacerPalette.secondary)
        }
    }

    private func submitDraft() {
        guard store.add(draftTitle) != nil else { return }
        draftTitle = ""
        if filter == .done {
            withAnimation(reduceMotion ? nil : .spring(response: 0.28, dampingFraction: 0.82)) {
                filter = .open
            }
        }
    }
}

/// Backward-compatible alias if any caller still refers to `TodoPanelSection`.
typealias TodoPanelSection = TodoDetailView

// MARK: - Interactive Borderless Todo Row

private struct TodoRowView: View {
    let item: TodoItem
    let onToggle: () -> Void
    let onRename: (String) -> Void
    let onDelete: () -> Void
    let onFocusText: () -> Void
    let onEditingChanged: (Bool) -> Void

    @State private var hovered = false
    @State private var deleteHovered = false
    @State private var editing = false
    @State private var editText = ""
    @FocusState private var editFocused: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private static let emeraldDark = Color(red: 0.20, green: 0.80, blue: 0.46)
    private static let emeraldLight = Color(red: 0.09, green: 0.57, blue: 0.29)

    var body: some View {
        let isLight = PacerPalette.light
        let emerald = isLight ? Self.emeraldLight : Self.emeraldDark

        HStack(spacing: 10) {
            Button(action: onToggle) {
                ZStack {
                    if item.isCompleted {
                        Circle()
                            .fill(emerald)
                            .frame(width: 16, height: 16)
                            .shadow(
                                color: emerald.opacity(isLight ? 0.28 : 0.46),
                                radius: 4,
                                x: 0,
                                y: 0
                            )
                            .overlay {
                                Image(systemName: "checkmark")
                                    .font(.system(size: 8.5, weight: .bold))
                                    .foregroundStyle(.white)
                            }
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.65).combined(with: .opacity))
                    } else {
                        Circle()
                            .strokeBorder(
                                hovered
                                    ? emerald.opacity(0.85)
                                    : PacerPalette.overlay(isLight ? 0.24 : 0.28),
                                lineWidth: 1.4
                            )
                            .background(
                                Circle()
                                    .fill(hovered ? emerald.opacity(isLight ? 0.08 : 0.12) : .clear)
                            )
                            .frame(width: 16, height: 16)
                            .transition(reduceMotion ? .opacity : .scale(scale: 0.85).combined(with: .opacity))
                    }
                }
                .frame(width: 19, height: 19)
                .animation(reduceMotion ? nil : .spring(response: 0.25, dampingFraction: 0.74), value: item.isCompleted)
                .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(L10n.text(item.isCompleted ? "widgets.todo.mark_open" : "widgets.todo.mark_done"))

            if editing {
                TextField("", text: $editText)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(PacerPalette.primary)
                    .focused($editFocused)
                    .onSubmit(commitRename)
                    .onExitCommand(perform: cancelRename)
                    .onChange(of: editFocused) { _, focused in
                        onEditingChanged(focused)
                        if !focused && editing { commitRename() }
                    }
            } else {
                Text(item.title)
                    .font(.system(size: 12.5, weight: item.isCompleted ? .regular : .medium))
                    .strikethrough(item.isCompleted, color: PacerPalette.tertiary)
                    .foregroundStyle(item.isCompleted ? PacerPalette.tertiary : PacerPalette.primary)
                    .lineLimit(1)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        editText = item.title
                        editing = true
                        onFocusText()
                        onEditingChanged(true)
                        editFocused = true
                    }
                    .onTapGesture(count: 1) {
                        onToggle()
                    }
            }

            if hovered && !editing {
                Button(action: onDelete) {
                    Image(systemName: "trash")
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(deleteHovered ? PacerPalette.danger : PacerPalette.danger.opacity(0.80))
                        .frame(width: 20, height: 20)
                        .background(
                            Circle().fill(PacerPalette.danger.opacity(deleteHovered ? 0.18 : 0.10))
                        )
                        .contentShape(Circle())
                }
                .buttonStyle(.plain)
                .onHover { deleteHovered = $0 }
                .help(L10n.text("widgets.todo.delete"))
                .accessibilityLabel(L10n.text("widgets.todo.delete"))
                .transition(.opacity)
            }
        }
        .frame(height: 28)
        .padding(.horizontal, 10)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(
                    editing
                        ? PacerPalette.overlay(isLight ? 0.05 : 0.07)
                        : (hovered ? PacerPalette.hover : .clear)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            editing ? emerald.opacity(isLight ? 0.35 : 0.42) : .clear,
                            lineWidth: 0.75
                        )
                )
        )
        .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: hovered)
        .onHover { hovering in
            hovered = hovering
            if !hovering { deleteHovered = false }
        }
        .onDisappear {
            if editing {
                editing = false
                onEditingChanged(false)
            }
        }
    }

    private func commitRename() {
        editing = false
        onEditingChanged(false)
        onRename(editText)
    }

    private func cancelRename() {
        editing = false
        editText = item.title
        onEditingChanged(false)
    }
}
