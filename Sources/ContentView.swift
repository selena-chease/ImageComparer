import SwiftUI
import AppKit
import UniformTypeIdentifiers

struct ContentView: View {
    @ObservedObject var vm: CompareViewModel
    @State private var isDropTargeted = false

    var body: some View {
        ZStack(alignment: .bottom) {
            HSplitView {
                if vm.showSidebar {
                    sidebarView
                        .frame(minWidth: 230, idealWidth: 270, maxWidth: 380)
                }

                mainStage
                    .frame(minWidth: 640, maxWidth: .infinity, maxHeight: .infinity)
            }

            if let message = vm.toastMessage {
                toastView(message: message, canUndo: vm.toastCanUndo)
                    .padding(.bottom, 18)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: vm.toastMessage)
        .overlay {
            if isDropTargeted {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(Color.accentColor, style: StrokeStyle(lineWidth: 3, dash: [8]))
                    .background(Color.accentColor.opacity(0.08))
                    .padding(10)
                    .allowsHitTesting(false)
            }
        }
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard let provider = providers.first else { return false }
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    vm.openDroppedURL(url)
                }
            }
            return true
        }
        .toolbar {
            toolbarContent
        }
        .navigationTitle(windowTitle)
        .navigationSubtitle(windowSubtitle)
        .onChange(of: vm.filterMode) { _, _ in
            vm.ensureValidSelectionAfterFilterChange()
        }
        .onChange(of: vm.searchText) { _, _ in
            vm.ensureValidSelectionAfterFilterChange()
        }
        .onChange(of: vm.selectedTag) { _, _ in
            vm.ensureValidSelectionAfterFilterChange()
        }
        .background(KeyEventMonitorView(vm: vm))
    }

    private var windowTitle: String {
        vm.folderURL?.lastPathComponent ?? "ImageCompare"
    }

    private var windowSubtitle: String {
        let total = vm.filteredGroups.count
        if let idx = vm.currentIndex, total > 0 {
            return "\(idx + 1) of \(total) • \(vm.comparableCount) comparable pairs (\(vm.totalImageCount) files)"
        }
        if vm.folderURL != nil {
            return "\(vm.comparableCount) comparable pairs • \(vm.totalImageCount) files"
        }
        return "Side-by-side U / X Image Reviewer"
    }

    // MARK: - Sidebar

    private var sidebarView: some View {
        VStack(spacing: 0) {
            VStack(spacing: 6) {
                Picker("Filter", selection: $vm.filterMode) {
                    ForEach(FilterMode.allCases) { mode in
                        Text(mode.rawValue).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .controlSize(.small)
                .labelsHidden()

                HStack(spacing: 5) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                        .font(.caption)
                    TextField("Filter…", text: $vm.searchText)
                        .textFieldStyle(.plain)
                        .font(.caption)
                    if !vm.searchText.isEmpty {
                        Button {
                            vm.searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 7)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6)
                        .fill(Color(nsColor: .controlBackgroundColor))
                )

                // Compact Sort + Tag row
                HStack(spacing: 4) {
                    Menu {
                        ForEach(SortField.allCases) { field in
                            Button {
                                vm.setSortField(field)
                            } label: {
                                if vm.sortField == field {
                                    Label(field.rawValue, systemImage: "checkmark")
                                } else {
                                    Text(field.rawValue)
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "arrow.up.arrow.down")
                                .font(.system(size: 10))
                                .foregroundStyle(.secondary)
                            Text(vm.sortField.shortLabel)
                                .font(.caption)
                                .lineLimit(1)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .help("Sort by \(vm.sortField.rawValue)")

                    Button {
                        vm.sortAscending.toggle()
                    } label: {
                        Image(systemName: vm.sortAscending ? "arrow.up" : "arrow.down")
                            .font(.system(size: 10, weight: .semibold))
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help(vm.sortAscending ? "Ascending (click to reverse)" : "Descending (click to reverse)")

                    Menu {
                        Button {
                            vm.selectedTag = .all
                        } label: {
                            if vm.selectedTag == .all {
                                Label("All Tags", systemImage: "checkmark")
                            } else {
                                Text("All Tags")
                            }
                        }

                        Button {
                            vm.selectedTag = .untagged
                        } label: {
                            if vm.selectedTag == .untagged {
                                Label("Untagged", systemImage: "checkmark")
                            } else {
                                Text("Untagged")
                            }
                        }

                        if !vm.availableTags.isEmpty {
                            Divider()
                            ForEach(vm.availableTags, id: \.name) { tag in
                                Button {
                                    vm.selectedTag = .tag(tag.name)
                                } label: {
                                    if vm.selectedTag == .tag(tag.name) {
                                        Label(tag.name, systemImage: "checkmark")
                                    } else {
                                        Text(tag.name)
                                    }
                                }
                            }
                        }
                    } label: {
                        HStack(spacing: 4) {
                            if case .tag(let name) = vm.selectedTag,
                               let found = vm.availableTags.first(where: { $0.name == name }) {
                                Circle()
                                    .fill(finderTagColor(found.colorIndex))
                                    .frame(width: 6, height: 6)
                            } else {
                                Image(systemName: "tag")
                                    .font(.system(size: 10))
                                    .foregroundStyle(.secondary)
                            }
                            Text(vm.selectedTag == .all ? "Tags" : vm.selectedTag.label)
                                .font(.caption)
                                .lineLimit(1)
                                .truncationMode(.tail)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .menuStyle(.borderedButton)
                    .controlSize(.small)
                    .help("Filter by macOS Finder tag")
                }

                HStack {
                    Toggle("Include subfolders", isOn: Binding(
                        get: { vm.includeSubfolders },
                        set: { vm.setIncludeSubfolders($0) }
                    ))
                    .toggleStyle(.checkbox)
                    .controlSize(.small)
                    .font(.caption)

                    Spacer()

                    if vm.hasActiveFilters {
                        Button("Reset") {
                            vm.clearFilters()
                        }
                        .buttonStyle(.link)
                        .font(.caption)
                    }
                }
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 7)

            Divider()

            if vm.isLoadingFolder {
                Spacer()
                ProgressView("Scanning folder…")
                Spacer()
            } else if vm.filteredGroups.isEmpty {
                Spacer()
                VStack(spacing: 6) {
                    Text("No matching images")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                    if vm.hasActiveFilters {
                        Button("Clear Filters") {
                            vm.clearFilters()
                        }
                        .buttonStyle(.link)
                    }
                    if vm.filterMode == .pairsOnly && !vm.allGroups.isEmpty {
                        Button("Show All Images") {
                            vm.filterMode = .allImages
                        }
                        .buttonStyle(.link)
                    }
                }
                .padding()
                Spacer()
            } else {
                ScrollViewReader { proxy in
                    List(vm.filteredGroups, selection: Binding(
                        get: { vm.selectedGroupID },
                        set: { newID in
                            if let id = newID {
                                vm.selectGroup(id: id)
                            }
                        }
                    )) { group in
                        SidebarGroupRow(group: group)
                            .tag(group.id)
                            .id(group.id)
                    }
                    .listStyle(.sidebar)
                    .onChange(of: vm.selectedGroupID) { _, newID in
                        if let id = newID {
                            withAnimation(.easeInOut(duration: 0.15)) {
                                proxy.scrollTo(id, anchor: .center)
                            }
                        }
                    }
                }
            }

            Divider()

            HStack {
                Text("\(vm.filteredGroups.count) groups")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                if !vm.undoStack.isEmpty {
                    Button {
                        vm.undoLastDelete()
                    } label: {
                        Label("Undo (\(vm.undoStack.count))", systemImage: "arrow.uturn.backward")
                            .font(.caption)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
        }
    }

    // MARK: - Main Comparison Stage

    @ViewBuilder
    private var mainStage: some View {
        if let group = vm.currentGroup {
            VStack(spacing: 0) {
                if vm.viewMode == .sideBySide {
                    HSplitView {
                        ImagePaneView(
                            title: "Left",
                            group: group,
                            variant: vm.leftVariant,
                            image: vm.leftImage,
                            isPreferred: vm.leftVariant?.url == group.preferredVariant?.url,
                            zoomScale: vm.zoomScale,
                            panOffset: vm.panOffset,
                            deleteShortcutHint: "⌘1",
                            onSelectVariant: { vm.setLeftVariant($0) },
                            onChangeType: { kind in
                                if let v = vm.leftVariant { vm.changeVariantType(v, to: kind) }
                            },
                            onDelete: { vm.deleteLeft() },
                            onReveal: { if let v = vm.leftVariant { vm.revealInFinder(v) } },
                            onZoomBy: { vm.setZoom(vm.zoomScale * $0) },
                            onPanDelta: { applyPanDelta($0) },
                            onToggleZoom: { toggleQuickZoom() }
                        )
                        .frame(minWidth: 260)

                        ImagePaneView(
                            title: "Right",
                            group: group,
                            variant: vm.rightVariant,
                            image: vm.rightImage,
                            isPreferred: vm.rightVariant?.url == group.preferredVariant?.url,
                            zoomScale: vm.zoomScale,
                            panOffset: vm.panOffset,
                            deleteShortcutHint: "⌘2",
                            onSelectVariant: { vm.setRightVariant($0) },
                            onChangeType: { kind in
                                if let v = vm.rightVariant { vm.changeVariantType(v, to: kind) }
                            },
                            onDelete: { vm.deleteRight() },
                            onReveal: { if let v = vm.rightVariant { vm.revealInFinder(v) } },
                            onZoomBy: { vm.setZoom(vm.zoomScale * $0) },
                            onPanDelta: { applyPanDelta($0) },
                            onToggleZoom: { toggleQuickZoom() }
                        )
                        .frame(minWidth: 260)
                    }
                } else {
                    SplitCurtainView(
                        group: group,
                        leftVariant: vm.leftVariant,
                        rightVariant: vm.rightVariant,
                        leftImage: vm.leftImage,
                        rightImage: vm.rightImage,
                        zoomScale: vm.zoomScale,
                        panOffset: vm.panOffset,
                        splitFraction: $vm.splitFraction,
                        onChangeLeftType: { kind in
                            if let v = vm.leftVariant { vm.changeVariantType(v, to: kind) }
                        },
                        onChangeRightType: { kind in
                            if let v = vm.rightVariant { vm.changeVariantType(v, to: kind) }
                        },
                        onDeleteLeft: { vm.deleteLeft() },
                        onDeleteRight: { vm.deleteRight() },
                        onZoomBy: { vm.setZoom(vm.zoomScale * $0) },
                        onPanDelta: { applyPanDelta($0) },
                        onToggleZoom: { toggleQuickZoom() }
                    )
                }

                Divider()
                bottomNavBar(group: group)
            }
        } else {
            emptyState
        }
    }

    private func bottomNavBar(group: ImageGroup) -> some View {
        HStack(spacing: 12) {
            // Base name (with subfolder when recursive)
            Text(group.displayPath)
                .font(.callout.weight(.medium))
                .lineLimit(1)
                .truncationMode(.middle)

            Spacer()

            if vm.canSwapTypes {
                Button {
                    vm.swapTypes()
                } label: {
                    Label("Swap Types", systemImage: "arrow.triangle.2.circlepath")
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help("Swap the variant types (filenames) of the Left and Right images (⇧⌘T)")
            }

            if vm.canDeleteBoth {
                Button(role: .destructive) {
                    vm.deleteBoth()
                } label: {
                    Label("Delete Both", systemImage: "trash")
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
                .help("Move both Left and Right variants to Trash (⌘3)")
            }

            if group.hasMultipleVariants, let preferred = group.preferredVariant {
                Button {
                    vm.keepPreferredAndTrashOthers()
                } label: {
                    Label("Keep \(preferred.kind.badgeText) & Trash Others", systemImage: "sparkles")
                }
                .buttonStyle(.borderedProminent)
                .tint(.teal)
                .controlSize(.small)
                .help("Keep highest-precedence variant (U > X > Original) and move others to Trash (⌘K)")
            }

            Divider().frame(height: 18)

            // Zoom controls
            HStack(spacing: 4) {
                Button { vm.zoomOut() } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom out (⌘-)")
                Text("\(Int(round(vm.zoomScale * 100)))%")
                    .font(.caption.monospacedDigit())
                    .frame(width: 44)
                Button { vm.zoomIn() } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.borderless)
                    .help("Zoom in (⌘+)")
                Button("Fit") { vm.resetZoomAndPan() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(vm.zoomScale <= 1.01)
                Button("2×") { vm.setZoom(2.0) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                Button("4×") { vm.setZoom(4.0) }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var emptyState: some View {
        VStack(spacing: 14) {
            Image(systemName: "rectangle.split.2x1")
                .font(.system(size: 48))
                .foregroundStyle(.secondary)
            Text("Compare Original, X, and U Images")
                .font(.title2.weight(.semibold))
            Text("Open or drop a folder to automatically pair images using U > X > Original precedence.")
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
            HStack(spacing: 10) {
                Button("Open Folder…") {
                    vm.chooseFolder()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                if vm.filterMode == .pairsOnly && !vm.allGroups.isEmpty {
                    Button("Show All Images") {
                        vm.filterMode = .allImages
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItem(placement: .navigation) {
            Button {
                vm.showSidebar.toggle()
            } label: {
                Image(systemName: "sidebar.left")
            }
            .help("Toggle Sidebar (⌘B)")
        }

        ToolbarItem(placement: .principal) {
            HStack(spacing: 6) {
                Button {
                    vm.goPrevious()
                } label: {
                    HStack(spacing: 4) {
                        Image(systemName: "chevron.left")
                        Text("Prev")
                    }
                }
                .disabled(vm.currentGroup == nil || (vm.currentIndex ?? 0) <= 0)
                .help("Previous image group (←)")

                if let idx = vm.currentIndex, !vm.filteredGroups.isEmpty {
                    let total = vm.filteredGroups.count
                    ZStack {
                        // Invisible widest-case placeholder keeps width stable and never truncates
                        Text("\(total) / \(total)")
                            .hidden()
                        Text("\(idx + 1) / \(total)")
                            .foregroundStyle(.secondary)
                    }
                    .font(.callout.monospacedDigit().weight(.medium))
                    .lineLimit(1)
                    .fixedSize()
                    .padding(.horizontal, 4)
                    .layoutPriority(1)
                }

                Button {
                    vm.goNext()
                } label: {
                    HStack(spacing: 4) {
                        Text("Next")
                        Image(systemName: "chevron.right")
                    }
                }
                .disabled(vm.currentGroup == nil || (vm.currentIndex ?? 0) >= vm.filteredGroups.count - 1)
                .help("Next image group (→)")
            }
            .fixedSize()
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                vm.chooseFolder()
            } label: {
                Label("Open Folder", systemImage: "folder.badge.plus")
            }
            .help("Choose Folder (⌘O)")

            Button {
                vm.reloadCurrentFolder()
            } label: {
                Label("Reload", systemImage: "arrow.clockwise")
            }
            .disabled(vm.folderURL == nil)
            .help("Reload Folder (⌘R)")

            Picker("View Mode", selection: $vm.viewMode) {
                ForEach(ViewMode.allCases) { mode in
                    Label(
                        mode.rawValue,
                        systemImage: mode == .sideBySide ? "rectangle.split.2x1" : "slider.horizontal.below.rectangle"
                    )
                    .tag(mode)
                }
            }
            .pickerStyle(.segmented)
            .help("Switch between Side-by-Side and Split Curtain (⌘\\)")

            Button {
                vm.swapPanes()
            } label: {
                Label("Swap", systemImage: "arrow.left.arrow.right")
            }
            .disabled(vm.currentGroup == nil)
            .help("Swap Left and Right panes")

            Toggle(isOn: $vm.confirmBeforeDelete) {
                Label("Confirm Trash", systemImage: "checkmark.shield")
            }
            .toggleStyle(.button)
            .help("Ask for confirmation before moving a file to Trash")
        }
    }

    // MARK: - Toast

    private func toastView(message: String, canUndo: Bool) -> some View {
        HStack(spacing: 12) {
            Text(message)
                .font(.callout.weight(.medium))
            if canUndo {
                Button("Undo ⌘Z") {
                    vm.undoLastDelete()
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.ultraThickMaterial, in: Capsule())
        .shadow(color: .black.opacity(0.28), radius: 10, y: 4)
    }

    // MARK: - Helpers

    private func applyPanDelta(_ normalizedDelta: CGSize) {
        guard vm.zoomScale > 1.01 else { return }
        let limit = (vm.zoomScale - 1.0) * 0.55
        let nextX = max(-limit, min(limit, vm.panOffset.width + normalizedDelta.width))
        let nextY = max(-limit, min(limit, vm.panOffset.height + normalizedDelta.height))
        vm.panOffset = CGSize(width: nextX, height: nextY)
    }

    private func toggleQuickZoom() {
        if vm.zoomScale > 1.1 {
            vm.resetZoomAndPan()
        } else {
            vm.setZoom(2.5)
        }
    }
}

// MARK: - Sidebar Row

struct SidebarGroupRow: View {
    let group: ImageGroup

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(group.baseKey)
                .font(.callout)
                .lineLimit(1)
                .truncationMode(.middle)

            if !group.relativeFolder.isEmpty {
                HStack(spacing: 3) {
                    Image(systemName: "folder")
                        .font(.system(size: 9))
                    Text(group.relativeFolder)
                        .font(.caption2)
                        .lineLimit(1)
                        .truncationMode(.head)
                }
                .foregroundStyle(.secondary)
            }

            HStack(spacing: 4) {
                ForEach(group.variants) { v in
                    let isPref = v.url == group.preferredVariant?.url && group.hasMultipleVariants
                    Text(v.kind.badgeText + (isPref ? " ★" : ""))
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 5)
                        .padding(.vertical, 1.5)
                        .background(
                            RoundedRectangle(cornerRadius: 4)
                                .fill(chipColor(v.kind).opacity(0.22))
                        )
                        .foregroundStyle(chipColor(v.kind))
                }
            }
        }
        .padding(.vertical, 3)
    }

    private func chipColor(_ kind: VariantKind) -> Color {
        switch kind {
        case .u: return .teal
        case .x: return .indigo
        case .original: return .secondary
        }
    }
}

func finderTagColor(_ colorIndex: Int) -> Color {
    switch colorIndex {
    case 1: return .gray
    case 2: return .green
    case 3: return .purple
    case 4: return .blue
    case 5: return .yellow
    case 6: return .red
    case 7: return .orange
    default: return .secondary
    }
}

// MARK: - Keyboard Navigation Monitor

/// Handles Left/Right arrow navigation cleanly without interfering when typing in the search TextField.
struct KeyEventMonitorView: NSViewRepresentable {
    let vm: CompareViewModel

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        context.coordinator.install(vm: vm)
        return view
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.vm = vm
    }

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    @MainActor
    final class Coordinator {
        var vm: CompareViewModel?
        private var monitor: Any?

        func install(vm: CompareViewModel) {
            self.vm = vm
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, let vm = self.vm else { return event }

                // Do not steal keystrokes while user is editing text (e.g., Search field)
                if let responder = NSApp.keyWindow?.firstResponder, responder is NSTextView {
                    return event
                }

                // Ignore when command/control/option modifiers are held (handled by menu commands)
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods.contains(.command) || mods.contains(.control) || mods.contains(.option) {
                    return event
                }

                switch event.keyCode {
                case 123: // Left arrow
                    vm.goPrevious()
                    return nil
                case 124: // Right arrow
                    vm.goNext()
                    return nil
                default:
                    return event
                }
            }
        }

        deinit {
            if let monitor {
                NSEvent.removeMonitor(monitor)
            }
        }
    }
}
