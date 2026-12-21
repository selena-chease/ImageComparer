import Foundation
import AppKit
import SwiftUI
import Combine

enum ViewMode: String, CaseIterable, Identifiable {
    case sideBySide = "Side by Side"
    case splitCurtain = "Split Curtain"

    var id: String { rawValue }
}

enum FilterMode: String, CaseIterable, Identifiable {
    case pairsOnly = "Comparable"
    case allImages = "All Images"

    var id: String { rawValue }
}

enum SortField: String, CaseIterable, Identifiable {
    case name = "Name"
    case dateModified = "Date Modified"
    case fileSize = "File Size"
    case resolution = "Resolution"
    case variantCount = "Variants"

    var id: String { rawValue }

    var shortLabel: String {
        switch self {
        case .name: return "Name"
        case .dateModified: return "Date"
        case .fileSize: return "Size"
        case .resolution: return "Res"
        case .variantCount: return "Variants"
        }
    }

    var defaultAscending: Bool {
        switch self {
        case .name: return true
        case .dateModified, .fileSize, .resolution, .variantCount: return false
        }
    }
}

enum TagFilter: Hashable {
    case all
    case untagged
    case tag(String)

    var label: String {
        switch self {
        case .all: return "All Tags"
        case .untagged: return "Untagged"
        case .tag(let name): return name
        }
    }
}

@MainActor
final class CompareViewModel: ObservableObject {
    @Published var folderURL: URL?
    @Published var allGroups: [ImageGroup] = []
    @Published var filterMode: FilterMode = .pairsOnly
    @Published var searchText: String = ""
    @Published var includeSubfolders: Bool = UserDefaults.standard.bool(forKey: CompareViewModel.includeSubfoldersKey)
    @Published var sortField: SortField = .name
    @Published var sortAscending: Bool = true
    @Published var selectedTag: TagFilter = .all
    @Published var selectedGroupID: String?

    @Published var leftVariantURL: URL?
    @Published var rightVariantURL: URL?

    @Published var viewMode: ViewMode = .sideBySide
    @Published var splitFraction: CGFloat = 0.5
    @Published var showSidebar: Bool = true
    @Published var confirmBeforeDelete: Bool = false

    // Synchronized zoom & normalized pan (-0.5 ... 0.5 relative to displayed image size)
    @Published var zoomScale: CGFloat = 1.0
    @Published var panOffset: CGSize = .zero

    // Loaded NSImages for current left/right panes
    @Published var leftImage: NSImage?
    @Published var rightImage: NSImage?
    @Published var isLoadingFolder: Bool = false

    // Undo / toast feedback
    @Published var undoStack: [UndoAction] = []
    @Published var toastMessage: String?
    @Published var toastCanUndo: Bool = false
    private var toastTask: Task<Void, Never>?

    // Image cache (bounded by NSCache)
    private let imageCache: NSCache<NSURL, NSImage> = {
        let cache = NSCache<NSURL, NSImage>()
        cache.countLimit = 24
        return cache
    }()

    private static let lastFolderKey = "ImageCompare.LastFolderPath"
    private static let includeSubfoldersKey = "ImageCompare.IncludeSubfolders"

    init() {
        restoreInitialFolder()
    }

    var availableTags: [FinderTag] {
        var seen: [String: FinderTag] = [:]
        for group in allGroups {
            for tag in group.allTags {
                if let existing = seen[tag.name] {
                    if existing.colorIndex == 0 && tag.colorIndex != 0 {
                        seen[tag.name] = tag
                    }
                } else {
                    seen[tag.name] = tag
                }
            }
        }
        return seen.values.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }

    var hasActiveFilters: Bool {
        !searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || selectedTag != .all
    }

    var filteredGroups: [ImageGroup] {
        let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let filtered = allGroups.filter { group in
            if filterMode == .pairsOnly && !group.hasMultipleVariants {
                return false
            }
            switch selectedTag {
            case .all:
                break
            case .untagged:
                if !group.allTags.isEmpty { return false }
            case .tag(let tagName):
                if !group.hasTag(named: tagName) { return false }
            }
            if !query.isEmpty {
                let matchesBase = group.baseKey.lowercased().contains(query)
                let matchesFolder = group.relativeFolder.lowercased().contains(query)
                let matchesFile = group.variants.contains { $0.filename.lowercased().contains(query) }
                return matchesBase || matchesFolder || matchesFile
            }
            return true
        }

        return filtered.sorted { lhs, rhs in
            let asc = sortAscending
            switch sortField {
            case .name:
                let cmp = lhs.id.localizedStandardCompare(rhs.id)
                return asc ? (cmp == .orderedAscending) : (cmp == .orderedDescending)
            case .dateModified:
                if lhs.latestModifiedDate != rhs.latestModifiedDate {
                    return asc
                        ? (lhs.latestModifiedDate < rhs.latestModifiedDate)
                        : (lhs.latestModifiedDate > rhs.latestModifiedDate)
                }
            case .fileSize:
                if lhs.maxFileSize != rhs.maxFileSize {
                    return asc
                        ? (lhs.maxFileSize < rhs.maxFileSize)
                        : (lhs.maxFileSize > rhs.maxFileSize)
                }
            case .resolution:
                if lhs.maxPixelCount != rhs.maxPixelCount {
                    return asc
                        ? (lhs.maxPixelCount < rhs.maxPixelCount)
                        : (lhs.maxPixelCount > rhs.maxPixelCount)
                }
            case .variantCount:
                if lhs.variants.count != rhs.variants.count {
                    return asc
                        ? (lhs.variants.count < rhs.variants.count)
                        : (lhs.variants.count > rhs.variants.count)
                }
            }
            return lhs.id.localizedStandardCompare(rhs.id) == .orderedAscending
        }
    }

    func setSortField(_ field: SortField) {
        if sortField == field {
            sortAscending.toggle()
        } else {
            sortField = field
            sortAscending = field.defaultAscending
        }
    }

    func setIncludeSubfolders(_ include: Bool) {
        guard includeSubfolders != include else { return }
        includeSubfolders = include
        UserDefaults.standard.set(include, forKey: Self.includeSubfoldersKey)
        reloadCurrentFolder()
    }

    func clearFilters() {
        searchText = ""
        selectedTag = .all
    }

    var currentIndex: Int? {
        guard let id = selectedGroupID else { return nil }
        return filteredGroups.firstIndex(where: { $0.id == id })
    }

    var currentGroup: ImageGroup? {
        guard let idx = currentIndex else { return nil }
        return filteredGroups[idx]
    }

    var leftVariant: ImageVariant? {
        guard let group = currentGroup, let url = leftVariantURL else { return nil }
        return group.variants.first(where: { $0.url == url })
    }

    var rightVariant: ImageVariant? {
        guard let group = currentGroup, let url = rightVariantURL else { return nil }
        return group.variants.first(where: { $0.url == url })
    }

    var canDeleteBoth: Bool {
        guard let left = leftVariant, let right = rightVariant else { return false }
        return left.url != right.url
    }

    var canSwapTypes: Bool {
        guard let left = leftVariant, let right = rightVariant else { return false }
        return left.url != right.url && left.kind != right.kind
    }

    var comparableCount: Int {
        allGroups.filter { $0.hasMultipleVariants }.count
    }

    var totalImageCount: Int {
        allGroups.reduce(0) { $0 + $1.variants.count }
    }

    // MARK: - Folder Loading

    private func restoreInitialFolder() {
        let fm = FileManager.default
        if let saved = UserDefaults.standard.string(forKey: Self.lastFolderKey),
           fm.fileExists(atPath: saved) {
            loadFolder(URL(fileURLWithPath: saved))
            return
        }

        // Default to the Waikiki site's images/ directory if present nearby
        let candidates = [
            "/Volumes/Samsung X5 SSD/Projektek/Site/images",
            URL(fileURLWithPath: Bundle.main.bundlePath)
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .deletingLastPathComponent()
                .appendingPathComponent("images").path
        ]
        for path in candidates where fm.fileExists(atPath: path) {
            loadFolder(URL(fileURLWithPath: path))
            return
        }
    }

    func chooseFolder() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Open Folder"
        panel.message = "Choose a folder containing images (and their U / X upscaled variants)."
        if let current = folderURL {
            panel.directoryURL = current
        }
        if panel.runModal() == .OK, let url = panel.url {
            loadFolder(url)
        }
    }

    func openDroppedURL(_ url: URL) {
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) else { return }
        if isDir.boolValue {
            loadFolder(url)
        } else {
            let folder = url.deletingLastPathComponent()
            let (baseKey, _) = ImageScanner.parseName(url.lastPathComponent)
            loadFolder(folder, focusBaseKey: baseKey)
        }
    }

    func reloadCurrentFolder() {
        guard let url = folderURL else { return }
        let keepID = selectedGroupID
        loadFolder(url, focusBaseKey: keepID)
    }

    func loadFolder(_ url: URL, focusBaseKey: String? = nil) {
        folderURL = url
        UserDefaults.standard.set(url.path, forKey: Self.lastFolderKey)
        isLoadingFolder = true
        imageCache.removeAllObjects()
        let recursive = includeSubfolders

        Task.detached(priority: .userInitiated) {
            let groups = ImageScanner.scanFolder(url, includeSubfolders: recursive)
            await MainActor.run {
                self.allGroups = groups
                self.isLoadingFolder = false

                // Reset tag filter if the chosen tag no longer exists in the newly scanned folder
                if case .tag(let tagName) = self.selectedTag,
                   !groups.contains(where: { $0.hasTag(named: tagName) }) {
                    self.selectedTag = .all
                }

                // If folder has no pairs at all, switch to All Images automatically so the user sees images
                if self.filterMode == .pairsOnly && !groups.contains(where: { $0.hasMultipleVariants }) && !groups.isEmpty {
                    self.filterMode = .allImages
                }

                let list = self.filteredGroups
                if let focus = focusBaseKey, list.contains(where: { $0.id == focus }) {
                    self.selectGroup(id: focus)
                } else if let first = list.first {
                    self.selectGroup(id: first.id)
                } else {
                    self.selectedGroupID = nil
                    self.leftVariantURL = nil
                    self.rightVariantURL = nil
                    self.leftImage = nil
                    self.rightImage = nil
                }
            }
        }
    }

    // MARK: - Selection & Navigation

    func selectGroup(id: String) {
        selectedGroupID = id
        resetZoomAndPan()
        if let group = allGroups.first(where: { $0.id == id }) {
            leftVariantURL = group.defaultLeft?.url
            rightVariantURL = group.defaultRight?.url
            loadCurrentImages()
            preloadAdjacentGroups()
        } else {
            leftVariantURL = nil
            rightVariantURL = nil
            leftImage = nil
            rightImage = nil
        }
    }

    func ensureValidSelectionAfterFilterChange() {
        let list = filteredGroups
        if let id = selectedGroupID, list.contains(where: { $0.id == id }) {
            return
        }
        if let first = list.first {
            selectGroup(id: first.id)
        } else {
            selectedGroupID = nil
            leftVariantURL = nil
            rightVariantURL = nil
            leftImage = nil
            rightImage = nil
        }
    }

    func goNext() {
        let list = filteredGroups
        guard !list.isEmpty else { return }
        if let idx = currentIndex {
            let nextIdx = min(idx + 1, list.count - 1)
            if nextIdx != idx {
                selectGroup(id: list[nextIdx].id)
            }
        } else {
            selectGroup(id: list[0].id)
        }
    }

    func goPrevious() {
        let list = filteredGroups
        guard !list.isEmpty else { return }
        if let idx = currentIndex {
            let prevIdx = max(idx - 1, 0)
            if prevIdx != idx {
                selectGroup(id: list[prevIdx].id)
            }
        } else {
            selectGroup(id: list[0].id)
        }
    }

    func setLeftVariant(_ variant: ImageVariant) {
        leftVariantURL = variant.url
        loadCurrentImages()
    }

    func setRightVariant(_ variant: ImageVariant) {
        rightVariantURL = variant.url
        loadCurrentImages()
    }

    func swapPanes() {
        guard leftVariantURL != nil || rightVariantURL != nil else { return }
        swap(&leftVariantURL, &rightVariantURL)
        swap(&leftImage, &rightImage)
    }

    // MARK: - Zoom & Pan

    func resetZoomAndPan() {
        zoomScale = 1.0
        panOffset = .zero
    }

    func zoomIn() {
        zoomScale = min(zoomScale * 1.4, 12.0)
    }

    func zoomOut() {
        let next = zoomScale / 1.4
        if next <= 1.02 {
            resetZoomAndPan()
        } else {
            zoomScale = next
        }
    }

    func setZoom(_ value: CGFloat) {
        let clamped = max(1.0, min(value, 12.0))
        zoomScale = clamped
        if clamped <= 1.01 {
            panOffset = .zero
        }
    }

    // MARK: - Deletion (Move to Trash) & Undo

    func deleteVariant(_ variant: ImageVariant) {
        if confirmBeforeDelete {
            let alert = NSAlert()
            alert.messageText = "Move \"\(variant.filename)\" to Trash?"
            alert.informativeText = "\(variant.kind.descriptionText) • \(variant.dimensionsText) • \(variant.fileSizeText)\n\nYou can still undo with ⌘Z or restore it from the Trash."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Move to Trash")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let previousFiltered = filteredGroups
        let previousIndex = currentIndex ?? 0

        var trashedURL: NSURL?
        do {
            try FileManager.default.trashItem(at: variant.url, resultingItemURL: &trashedURL)
        } catch {
            showToast("Failed to trash \(variant.filename): \(error.localizedDescription)", canUndo: false)
            return
        }

        if let resulting = trashedURL as URL? {
            undoStack.append(.trash([
                TrashedRecord(
                    originalURL: variant.url,
                    trashedURL: resulting,
                    filename: variant.filename
                )
            ]))
        }
        imageCache.removeObject(forKey: variant.url as NSURL)

        // Update in-memory groups
        if let gIdx = allGroups.firstIndex(where: { $0.id == variant.groupID }) {
            allGroups[gIdx].variants.removeAll(where: { $0.url == variant.url })
            if allGroups[gIdx].variants.isEmpty {
                allGroups.remove(at: gIdx)
            }
        }

        // Keep selection smooth: stay on group if still visible in current filter, otherwise move to next item at same index
        let newFiltered = filteredGroups
        if let group = newFiltered.first(where: { $0.id == variant.groupID }) {
            // Re-pick left/right if the deleted variant was shown
            if leftVariantURL == variant.url || rightVariantURL == variant.url {
                leftVariantURL = group.defaultLeft?.url
                rightVariantURL = group.defaultRight?.url
            }
            loadCurrentImages()
        } else if !newFiltered.isEmpty {
            let targetIndex = min(previousIndex, newFiltered.count - 1)
            selectGroup(id: newFiltered[targetIndex].id)
        } else {
            selectedGroupID = nil
            leftVariantURL = nil
            rightVariantURL = nil
            leftImage = nil
            rightImage = nil
            _ = previousFiltered
        }

        showToast("Moved \"\(variant.filename)\" to Trash", canUndo: true)
    }

    func deleteLeft() {
        guard let v = leftVariant else { return }
        deleteVariant(v)
    }

    func deleteRight() {
        guard let v = rightVariant else { return }
        deleteVariant(v)
    }

    func deleteBoth() {
        guard let group = currentGroup,
              let left = leftVariant,
              let right = rightVariant,
              left.url != right.url else { return }

        let targets = [left, right]
        if confirmBeforeDelete {
            let names = targets.map { $0.filename }.joined(separator: "\n")
            let alert = NSAlert()
            alert.messageText = "Move both variants to Trash?"
            alert.informativeText = "\(names)\n\nYou can still undo with ⌘Z or restore them from the Trash."
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Move Both to Trash")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let previousIndex = currentIndex ?? 0
        var batchRecords: [TrashedRecord] = []
        var trashedURLs: Set<URL> = []

        for v in targets {
            var trashedURL: NSURL?
            do {
                try FileManager.default.trashItem(at: v.url, resultingItemURL: &trashedURL)
                if let resulting = trashedURL as URL? {
                    batchRecords.append(TrashedRecord(originalURL: v.url, trashedURL: resulting, filename: v.filename))
                }
                imageCache.removeObject(forKey: v.url as NSURL)
                trashedURLs.insert(v.url)
            } catch {
                showToast("Failed to trash \(v.filename): \(error.localizedDescription)", canUndo: !batchRecords.isEmpty)
            }
        }

        guard !trashedURLs.isEmpty else { return }
        if !batchRecords.isEmpty {
            undoStack.append(.trash(batchRecords))
        }

        if let gIdx = allGroups.firstIndex(where: { $0.id == group.id }) {
            allGroups[gIdx].variants.removeAll(where: { trashedURLs.contains($0.url) })
            if allGroups[gIdx].variants.isEmpty {
                allGroups.remove(at: gIdx)
            }
        }

        let newFiltered = filteredGroups
        if let updatedGroup = newFiltered.first(where: { $0.id == group.id }) {
            leftVariantURL = updatedGroup.defaultLeft?.url
            rightVariantURL = updatedGroup.defaultRight?.url
            loadCurrentImages()
        } else if !newFiltered.isEmpty {
            let targetIndex = min(previousIndex, newFiltered.count - 1)
            selectGroup(id: newFiltered[targetIndex].id)
        } else {
            selectedGroupID = nil
            leftVariantURL = nil
            rightVariantURL = nil
            leftImage = nil
            rightImage = nil
        }

        showToast("Moved both variants to Trash", canUndo: true)
    }

    func keepPreferredAndTrashOthers() {
        guard let group = currentGroup,
              let preferred = group.preferredVariant,
              group.variants.count >= 2 else { return }

        let toDelete = group.variants.filter { $0.url != preferred.url }
        if confirmBeforeDelete {
            let names = toDelete.map { $0.filename }.joined(separator: "\n")
            let alert = NSAlert()
            alert.messageText = "Keep \"\(preferred.filename)\" and trash \(toDelete.count) other variant(s)?"
            alert.informativeText = names
            alert.alertStyle = .warning
            alert.addButton(withTitle: "Move Others to Trash")
            alert.addButton(withTitle: "Cancel")
            guard alert.runModal() == .alertFirstButtonReturn else { return }
        }

        let previousIndex = currentIndex ?? 0
        var batchRecords: [TrashedRecord] = []
        var trashedCount = 0

        for v in toDelete {
            var trashedURL: NSURL?
            if (try? FileManager.default.trashItem(at: v.url, resultingItemURL: &trashedURL)) != nil {
                if let resulting = trashedURL as URL? {
                    batchRecords.append(TrashedRecord(originalURL: v.url, trashedURL: resulting, filename: v.filename))
                }
                imageCache.removeObject(forKey: v.url as NSURL)
                trashedCount += 1
            }
        }

        if !batchRecords.isEmpty {
            undoStack.append(.trash(batchRecords))
        }

        if let gIdx = allGroups.firstIndex(where: { $0.id == group.id }) {
            allGroups[gIdx].variants = [preferred]
        }

        let newFiltered = filteredGroups
        if newFiltered.contains(where: { $0.id == group.id }) {
            leftVariantURL = preferred.url
            rightVariantURL = nil
            loadCurrentImages()
        } else if !newFiltered.isEmpty {
            selectGroup(id: newFiltered[min(previousIndex, newFiltered.count - 1)].id)
        } else {
            selectedGroupID = nil
            leftVariantURL = nil
            rightVariantURL = nil
            leftImage = nil
            rightImage = nil
        }

        showToast("Kept \(preferred.kind.badgeText), moved \(trashedCount) variant(s) to Trash", canUndo: true)
    }

    // MARK: - Type Renaming & Swapping

    private func targetURL(for variant: ImageVariant, kind: VariantKind) -> URL {
        let dir = variant.url.deletingLastPathComponent()
        let ext = variant.url.pathExtension
        let stem = "\(variant.baseKey)\(kind.filenameSuffix)"
        let filename = ext.isEmpty ? stem : "\(stem).\(ext)"
        return dir.appendingPathComponent(filename)
    }

    func changeVariantType(_ variant: ImageVariant, to targetKind: VariantKind) {
        guard variant.kind != targetKind else { return }

        let destURL = targetURL(for: variant, kind: targetKind)
        let fm = FileManager.default

        if destURL != variant.url && fm.fileExists(atPath: destURL.path) {
            showToast("\"\(destURL.lastPathComponent)\" already exists — use Swap Types to exchange", canUndo: false)
            return
        }

        do {
            try fm.moveItem(at: variant.url, to: destURL)
        } catch {
            showToast("Failed to rename \(variant.filename): \(error.localizedDescription)", canUndo: false)
            return
        }

        applyInMemoryRename(from: variant.url, to: destURL, groupID: variant.groupID)
        undoStack.append(.rename(from: variant.url, to: destURL, groupID: variant.groupID))
        showToast("Changed to \(targetKind.badgeText): \"\(destURL.lastPathComponent)\"", canUndo: true)
    }

    func swapTypes() {
        guard let group = currentGroup,
              let left = leftVariant,
              let right = rightVariant,
              left.url != right.url,
              left.kind != right.kind else { return }

        let newLeftURL = targetURL(for: left, kind: right.kind)
        let newRightURL = targetURL(for: right, kind: left.kind)
        let fm = FileManager.default

        if newLeftURL == newRightURL {
            showToast("Cannot swap types: both files would have the same name", canUndo: false)
            return
        }
        if newLeftURL != right.url && fm.fileExists(atPath: newLeftURL.path) {
            showToast("Cannot swap: \"\(newLeftURL.lastPathComponent)\" already exists", canUndo: false)
            return
        }
        if newRightURL != left.url && fm.fileExists(atPath: newRightURL.path) {
            showToast("Cannot swap: \"\(newRightURL.lastPathComponent)\" already exists", canUndo: false)
            return
        }

        do {
            try performSafeSwapOnDisk(
                firstFrom: left.url,
                firstTo: newLeftURL,
                secondFrom: right.url,
                secondTo: newRightURL
            )
        } catch {
            showToast("Failed to swap types: \(error.localizedDescription)", canUndo: false)
            return
        }

        applyInMemorySwap(
            firstFrom: left.url,
            firstTo: newLeftURL,
            secondFrom: right.url,
            secondTo: newRightURL,
            groupID: group.id
        )
        undoStack.append(.swap(
            firstFrom: left.url,
            firstTo: newLeftURL,
            secondFrom: right.url,
            secondTo: newRightURL,
            groupID: group.id
        ))
        showToast("Swapped types: \(left.kind.badgeText) ↔ \(right.kind.badgeText)", canUndo: true)
    }

    private func performSafeSwapOnDisk(firstFrom: URL, firstTo: URL, secondFrom: URL, secondTo: URL) throws {
        let fm = FileManager.default
        let dir = firstFrom.deletingLastPathComponent()
        let tempURL = dir.appendingPathComponent(".imagecompare-swap-\(UUID().uuidString).tmp")

        try fm.moveItem(at: firstFrom, to: tempURL)
        do {
            try fm.moveItem(at: secondFrom, to: secondTo)
        } catch {
            try? fm.moveItem(at: tempURL, to: firstFrom)
            throw error
        }
        do {
            try fm.moveItem(at: tempURL, to: firstTo)
        } catch {
            try? fm.moveItem(at: secondTo, to: secondFrom)
            try? fm.moveItem(at: tempURL, to: firstFrom)
            throw error
        }
    }

    private func applyInMemoryRename(from oldURL: URL, to newURL: URL, groupID: String) {
        if let cached = imageCache.object(forKey: oldURL as NSURL) {
            imageCache.removeObject(forKey: oldURL as NSURL)
            imageCache.setObject(cached, forKey: newURL as NSURL)
        }

        let newFilename = newURL.lastPathComponent
        let (newBaseKey, newKind) = ImageScanner.parseName(newFilename)

        if let gIdx = allGroups.firstIndex(where: { $0.id == groupID }),
           let vIdx = allGroups[gIdx].variants.firstIndex(where: { $0.url == oldURL }) {
            let old = allGroups[gIdx].variants[vIdx]
            allGroups[gIdx].variants[vIdx] = ImageVariant(
                url: newURL,
                filename: newFilename,
                baseKey: newBaseKey,
                relativeFolder: old.relativeFolder,
                kind: newKind,
                fileSize: old.fileSize,
                pixelWidth: old.pixelWidth,
                pixelHeight: old.pixelHeight,
                modifiedDate: old.modifiedDate,
                tags: old.tags
            )
            allGroups[gIdx].variants.sort { lhs, rhs in
                if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
                return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
            }
        }

        if leftVariantURL == oldURL { leftVariantURL = newURL }
        if rightVariantURL == oldURL { rightVariantURL = newURL }
    }

    private func applyInMemorySwap(firstFrom: URL, firstTo: URL, secondFrom: URL, secondTo: URL, groupID: String) {
        let cachedFirst = imageCache.object(forKey: firstFrom as NSURL)
        let cachedSecond = imageCache.object(forKey: secondFrom as NSURL)
        imageCache.removeObject(forKey: firstFrom as NSURL)
        imageCache.removeObject(forKey: secondFrom as NSURL)
        if let cachedFirst { imageCache.setObject(cachedFirst, forKey: firstTo as NSURL) }
        if let cachedSecond { imageCache.setObject(cachedSecond, forKey: secondTo as NSURL) }

        if let gIdx = allGroups.firstIndex(where: { $0.id == groupID }) {
            let oldFirst = allGroups[gIdx].variants.first(where: { $0.url == firstFrom })
            let oldSecond = allGroups[gIdx].variants.first(where: { $0.url == secondFrom })

            if let oldFirst, let idx = allGroups[gIdx].variants.firstIndex(where: { $0.url == firstFrom }) {
                let name = firstTo.lastPathComponent
                let (baseKey, kind) = ImageScanner.parseName(name)
                allGroups[gIdx].variants[idx] = ImageVariant(
                    url: firstTo,
                    filename: name,
                    baseKey: baseKey,
                    relativeFolder: oldFirst.relativeFolder,
                    kind: kind,
                    fileSize: oldFirst.fileSize,
                    pixelWidth: oldFirst.pixelWidth,
                    pixelHeight: oldFirst.pixelHeight,
                    modifiedDate: oldFirst.modifiedDate,
                    tags: oldFirst.tags
                )
            }
            if let oldSecond, let idx = allGroups[gIdx].variants.firstIndex(where: { $0.url == secondFrom }) {
                let name = secondTo.lastPathComponent
                let (baseKey, kind) = ImageScanner.parseName(name)
                allGroups[gIdx].variants[idx] = ImageVariant(
                    url: secondTo,
                    filename: name,
                    baseKey: baseKey,
                    relativeFolder: oldSecond.relativeFolder,
                    kind: kind,
                    fileSize: oldSecond.fileSize,
                    pixelWidth: oldSecond.pixelWidth,
                    pixelHeight: oldSecond.pixelHeight,
                    modifiedDate: oldSecond.modifiedDate,
                    tags: oldSecond.tags
                )
            }
            allGroups[gIdx].variants.sort { lhs, rhs in
                if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
                return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
            }
        }

        let oldLeft = leftVariantURL
        let oldRight = rightVariantURL
        if oldLeft == firstFrom { leftVariantURL = firstTo }
        else if oldLeft == secondFrom { leftVariantURL = secondTo }

        if oldRight == firstFrom { rightVariantURL = firstTo }
        else if oldRight == secondFrom { rightVariantURL = secondTo }
    }

    func undoLastDelete() {
        guard let action = undoStack.popLast() else { return }

        switch action {
        case .trash(let records):
            var restoredRecords: [TrashedRecord] = []
            var lastBaseKey: String?

            for record in records {
                do {
                    try FileManager.default.moveItem(at: record.trashedURL, to: record.originalURL)
                } catch {
                    showToast("Could not restore \(record.filename): \(error.localizedDescription)", canUndo: false)
                    continue
                }

                let (baseKey, kind) = ImageScanner.parseName(record.filename)
                let relFolder = (includeSubfolders && folderURL != nil)
                    ? ImageScanner.relativeFolderPath(of: record.originalURL, relativeTo: folderURL!)
                    : ""
                let values = try? record.originalURL.resourceValues(forKeys: [.fileSizeKey, .contentModificationDateKey, .tagNamesKey])
                let size = values?.fileSize ?? 0
                let modDate = values?.contentModificationDate ?? .distantPast
                let tags = ImageScanner.readFinderTags(url: record.originalURL, tagNames: values?.tagNames)
                let (w, h) = ImageScanner.readPixelDimensions(url: record.originalURL)
                let restored = ImageVariant(
                    url: record.originalURL,
                    filename: record.filename,
                    baseKey: baseKey,
                    relativeFolder: relFolder,
                    kind: kind,
                    fileSize: Int64(size),
                    pixelWidth: w,
                    pixelHeight: h,
                    modifiedDate: modDate,
                    tags: tags
                )

                if let idx = allGroups.firstIndex(where: { $0.id == restored.groupID }) {
                    if !allGroups[idx].variants.contains(where: { $0.url == restored.url }) {
                        allGroups[idx].variants.append(restored)
                        allGroups[idx].variants.sort { $0.kind < $1.kind }
                    }
                } else {
                    allGroups.append(ImageGroup(baseKey: baseKey, relativeFolder: relFolder, variants: [restored]))
                    allGroups.sort { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
                }

                restoredRecords.append(record)
                lastBaseKey = restored.groupID
            }

            if let baseKey = lastBaseKey, filteredGroups.contains(where: { $0.id == baseKey }) {
                selectGroup(id: baseKey)
            }

            if restoredRecords.count == 1, let first = restoredRecords.first {
                showToast("Restored \"\(first.filename)\"", canUndo: !undoStack.isEmpty)
            } else if restoredRecords.count > 1 {
                showToast("Restored \(restoredRecords.count) files", canUndo: !undoStack.isEmpty)
            }

        case .rename(let from, let to, let groupID):
            do {
                try FileManager.default.moveItem(at: to, to: from)
            } catch {
                showToast("Could not undo rename: \(error.localizedDescription)", canUndo: false)
                return
            }
            applyInMemoryRename(from: to, to: from, groupID: groupID)
            if selectedGroupID != groupID, filteredGroups.contains(where: { $0.id == groupID }) {
                selectGroup(id: groupID)
            }
            showToast("Restored \"\(from.lastPathComponent)\"", canUndo: !undoStack.isEmpty)

        case .swap(let firstFrom, let firstTo, let secondFrom, let secondTo, let groupID):
            do {
                try performSafeSwapOnDisk(
                    firstFrom: firstTo,
                    firstTo: firstFrom,
                    secondFrom: secondTo,
                    secondTo: secondFrom
                )
            } catch {
                showToast("Could not undo type swap: \(error.localizedDescription)", canUndo: false)
                return
            }
            applyInMemorySwap(
                firstFrom: firstTo,
                firstTo: firstFrom,
                secondFrom: secondTo,
                secondTo: secondFrom,
                groupID: groupID
            )
            if selectedGroupID != groupID, filteredGroups.contains(where: { $0.id == groupID }) {
                selectGroup(id: groupID)
            }
            showToast("Undid type swap", canUndo: !undoStack.isEmpty)
        }
    }

    func revealInFinder(_ variant: ImageVariant) {
        NSWorkspace.shared.activateFileViewerSelecting([variant.url])
    }

    // MARK: - Async Image Loading & Preloading

    private func loadCurrentImages() {
        let targetLeft = leftVariantURL
        let targetRight = rightVariantURL

        if let u = targetLeft, let cached = imageCache.object(forKey: u as NSURL) {
            leftImage = cached
        } else {
            leftImage = nil
        }

        if let u = targetRight, let cached = imageCache.object(forKey: u as NSURL) {
            rightImage = cached
        } else {
            rightImage = nil
        }

        Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            let loadedLeft = targetLeft.flatMap { Self.decodeImage(at: $0) }
            let loadedRight = targetRight.flatMap { Self.decodeImage(at: $0) }

            await MainActor.run {
                if let u = targetLeft, let img = loadedLeft {
                    self.imageCache.setObject(img, forKey: u as NSURL)
                    if self.leftVariantURL == u { self.leftImage = img }
                }
                if let u = targetRight, let img = loadedRight {
                    self.imageCache.setObject(img, forKey: u as NSURL)
                    if self.rightVariantURL == u { self.rightImage = img }
                }
            }
        }
    }

    private func preloadAdjacentGroups() {
        let list = filteredGroups
        guard let idx = currentIndex else { return }
        var urlsToWarm: [URL] = []
        for offset in [1, -1] {
            let neighbor = idx + offset
            if neighbor >= 0 && neighbor < list.count {
                let g = list[neighbor]
                if let l = g.defaultLeft?.url, imageCache.object(forKey: l as NSURL) == nil {
                    urlsToWarm.append(l)
                }
                if let r = g.defaultRight?.url, imageCache.object(forKey: r as NSURL) == nil {
                    urlsToWarm.append(r)
                }
            }
        }
        guard !urlsToWarm.isEmpty else { return }

        Task.detached(priority: .utility) { [weak self] in
            guard let self else { return }
            for u in urlsToWarm {
                if let img = Self.decodeImage(at: u) {
                    await MainActor.run {
                        self.imageCache.setObject(img, forKey: u as NSURL)
                    }
                }
            }
        }
    }

    nonisolated private static func decodeImage(at url: URL) -> NSImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else {
            return NSImage(contentsOf: url)
        }
        // Apply EXIF orientation automatically when decoding
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 6000
        ]
        if let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) {
            return NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        }
        return NSImage(contentsOf: url)
    }

    // MARK: - Toast

    private func showToast(_ message: String, canUndo: Bool) {
        toastTask?.cancel()
        toastMessage = message
        toastCanUndo = canUndo
        toastTask = Task {
            try? await Task.sleep(for: .seconds(4.5))
            if !Task.isCancelled {
                toastMessage = nil
                toastCanUndo = false
            }
        }
    }
}
