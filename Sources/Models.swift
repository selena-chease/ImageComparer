import Foundation
import AppKit
import ImageIO

// MARK: - Variant Model

enum VariantKind: Int, Comparable, CaseIterable, Identifiable {
    case original = 0
    case x = 1
    case u = 2

    var id: Int { rawValue }

    static func < (lhs: VariantKind, rhs: VariantKind) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    var badgeText: String {
        switch self {
        case .original: return "Original"
        case .x: return "X"
        case .u: return "U"
        }
    }

    var filenameSuffix: String {
        switch self {
        case .original: return ""
        case .x: return "-X"
        case .u: return "-U"
        }
    }

    var descriptionText: String {
        switch self {
        case .original: return "Base / Original"
        case .x: return "Upscaled (X)"
        case .u: return "Pro Upscaled (U)"
        }
    }
}

struct FinderTag: Hashable {
    let name: String
    let colorIndex: Int // 0=none, 1=Gray, 2=Green, 3=Purple, 4=Blue, 5=Yellow, 6=Red, 7=Orange
}

struct ImageVariant: Identifiable, Hashable {
    let url: URL
    let filename: String
    let baseKey: String
    let relativeFolder: String
    let kind: VariantKind
    let fileSize: Int64
    let pixelWidth: Int
    let pixelHeight: Int
    let modifiedDate: Date
    let tags: [FinderTag]

    var id: URL { url }

    var groupID: String {
        relativeFolder.isEmpty ? baseKey : "\(relativeFolder)/\(baseKey)"
    }

    var dimensionsText: String {
        guard pixelWidth > 0 && pixelHeight > 0 else { return "—" }
        return "\(pixelWidth) × \(pixelHeight)"
    }

    var aspectRatioText: String {
        guard pixelWidth > 0 && pixelHeight > 0 else { return "" }

        let w = Double(pixelWidth)
        let h = Double(pixelHeight)
        let ratio = w / h

        let standardRatios: [(Int, Int)] = [
            (1, 1),
            (5, 4), (4, 5),
            (4, 3), (3, 4),
            (3, 2), (2, 3),
            (16, 10), (10, 16),
            (16, 9), (9, 16),
            (2, 1), (1, 2),
            (21, 9), (9, 21),
            (3, 1), (1, 3),
            (32, 9), (9, 32)
        ]

        var bestMatch: (label: String, error: Double)?
        for (rw, rh) in standardRatios {
            let target = Double(rw) / Double(rh)
            let relError = abs(ratio - target) / target
            if relError <= 0.025 {
                if bestMatch == nil || relError < bestMatch!.error {
                    bestMatch = ("\(rw):\(rh)", relError)
                }
            }
        }
        if let match = bestMatch {
            return match.label
        }

        let divisor = Self.gcd(pixelWidth, pixelHeight)
        let rw = pixelWidth / divisor
        let rh = pixelHeight / divisor
        if max(rw, rh) <= 12 {
            return "\(rw):\(rh)"
        }

        if pixelWidth >= pixelHeight {
            return "\(Self.formatRoundedDecimal(ratio)):1"
        } else {
            return "1:\(Self.formatRoundedDecimal(h / w))"
        }
    }

    private static func gcd(_ a: Int, _ b: Int) -> Int {
        var x = abs(a)
        var y = abs(b)
        while y != 0 {
            let t = x % y
            x = y
            y = t
        }
        return max(x, 1)
    }

    private static func formatRoundedDecimal(_ value: Double) -> String {
        let rounded = (value * 100).rounded() / 100
        if rounded.truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.0f", rounded)
        }
        if (rounded * 10).truncatingRemainder(dividingBy: 1) == 0 {
            return String(format: "%.1f", rounded)
        }
        return String(format: "%.2f", rounded)
    }

    var megapixelsText: String {
        guard pixelWidth > 0 && pixelHeight > 0 else { return "" }
        let mp = Double(pixelWidth * pixelHeight) / 1_000_000.0
        return String(format: "%.1f MP", mp)
    }

    var fileSizeText: String {
        ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}

struct ImageGroup: Identifiable, Hashable {
    let baseKey: String
    let relativeFolder: String
    var variants: [ImageVariant] // sorted ascending by VariantKind (.original, .x, .u)

    var id: String {
        relativeFolder.isEmpty ? baseKey : "\(relativeFolder)/\(baseKey)"
    }

    var displayPath: String {
        relativeFolder.isEmpty ? baseKey : "\(relativeFolder)/\(baseKey)"
    }

    var latestModifiedDate: Date {
        variants.map(\.modifiedDate).max() ?? .distantPast
    }

    var maxFileSize: Int64 {
        variants.map(\.fileSize).max() ?? 0
    }

    var maxPixelCount: Int {
        variants.map { $0.pixelWidth * $0.pixelHeight }.max() ?? 0
    }

    var allTags: [FinderTag] {
        var seen: [String: FinderTag] = [:]
        for v in variants {
            for tag in v.tags {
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

    func hasTag(named name: String) -> Bool {
        variants.contains { v in v.tags.contains { $0.name == name } }
    }

    /// Highest-precedence variant according to -U > -X > Original.
    var preferredVariant: ImageVariant? {
        variants.max(by: { $0.kind < $1.kind })
    }

    /// Default pair to show side by side:
    /// - 3 variants (Orig, -X, -U): compare -X (left) vs -U (right)
    /// - 2 variants: lower priority (left) vs higher priority (right)
    /// - 1 variant: left = variant, right = nil
    var defaultLeft: ImageVariant? {
        guard !variants.isEmpty else { return nil }
        if variants.count == 1 { return variants[0] }
        return variants[variants.count - 2]
    }

    var defaultRight: ImageVariant? {
        guard variants.count >= 2 else { return nil }
        return variants[variants.count - 1]
    }

    var hasMultipleVariants: Bool {
        variants.count >= 2
    }
}

struct TrashedRecord {
    let originalURL: URL
    let trashedURL: URL
    let filename: String
}

enum UndoAction {
    case trash([TrashedRecord])
    case rename(from: URL, to: URL, groupID: String)
    case swap(firstFrom: URL, firstTo: URL, secondFrom: URL, secondTo: URL, groupID: String)
}

// MARK: - Image Scanner & Metadata Reader

enum ImageScanner {
    static let supportedExtensions: Set<String> = [
        "jpg", "jpeg", "png", "webp", "heic", "heif", "tif", "tiff"
    ]

    /// Parses filename stem according to repo precedence:
    /// Only trailing "-U" or "-X" denotes an upscaled variant;
    /// e.g. "yemen-press-briefing-Y-X.jpg" has base "yemen-press-briefing-Y" and kind .x.
    static func parseName(_ filename: String) -> (baseKey: String, kind: VariantKind) {
        let stem = (filename as NSString).deletingPathExtension
        if stem.hasSuffix("-U") && stem.count > 2 {
            return (String(stem.dropLast(2)), .u)
        }
        if stem.hasSuffix("-X") && stem.count > 2 {
            return (String(stem.dropLast(2)), .x)
        }
        return (stem, .original)
    }

    static func readPixelDimensions(url: URL) -> (Int, Int) {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        else { return (0, 0) }

        var w = props[kCGImagePropertyPixelWidth] as? Int ?? 0
        var h = props[kCGImagePropertyPixelHeight] as? Int ?? 0
        if let orientation = props[kCGImagePropertyOrientation] as? Int,
           [5, 6, 7, 8].contains(orientation) {
            swap(&w, &h)
        }
        return (w, h)
    }

    static func readFinderTags(url: URL, tagNames: [String]?) -> [FinderTag] {
        guard let names = tagNames, !names.isEmpty else { return [] }

        // Try reading Finder color indices from xattr (format: "TagName\n<colorIndex>")
        var colorByName: [String: Int] = [:]
        let attrName = "com.apple.metadata:_kMDItemUserTags"
        let size = getxattr(url.path, attrName, nil, 0, 0, 0)
        if size > 0 {
            var buffer = Data(count: size)
            let read = buffer.withUnsafeMutableBytes { ptr in
                getxattr(url.path, attrName, ptr.baseAddress, size, 0, 0)
            }
            if read > 0,
               let plist = try? PropertyListSerialization.propertyList(from: buffer, options: [], format: nil) as? [String] {
                for entry in plist {
                    let parts = entry.split(separator: "\n", maxSplits: 1)
                    let name = String(parts[0])
                    let colorIdx = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
                    colorByName[name] = colorIdx
                }
            }
        }

        return names.map { name in
            let idx = colorByName[name] ?? defaultColorIndex(forTagName: name)
            return FinderTag(name: name, colorIndex: idx)
        }
    }

    private static func defaultColorIndex(forTagName name: String) -> Int {
        switch name.lowercased() {
        case "gray", "grey": return 1
        case "green": return 2
        case "purple": return 3
        case "blue": return 4
        case "yellow": return 5
        case "red": return 6
        case "orange": return 7
        default: return 0
        }
    }

    static func relativeFolderPath(of fileURL: URL, relativeTo rootURL: URL) -> String {
        let rootPath = rootURL.standardizedFileURL.path
        let parentPath = fileURL.deletingLastPathComponent().standardizedFileURL.path
        if parentPath == rootPath {
            return ""
        }
        let prefix = rootPath.hasSuffix("/") ? rootPath : rootPath + "/"
        if parentPath.hasPrefix(prefix) {
            return String(parentPath.dropFirst(prefix.count))
        }
        return ""
    }

    static func scanFolder(_ folderURL: URL, includeSubfolders: Bool = false) -> [ImageGroup] {
        let fm = FileManager.default
        let resourceKeys: [URLResourceKey] = [
            .isRegularFileKey,
            .fileSizeKey,
            .contentModificationDateKey,
            .tagNamesKey
        ]
        let keySet = Set(resourceKeys)

        var fileURLs: [URL] = []
        if includeSubfolders {
            if let enumerator = fm.enumerator(
                at: folderURL,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles, .skipsPackageDescendants]
            ) {
                for case let url as URL in enumerator {
                    fileURLs.append(url)
                }
            }
        } else {
            fileURLs = (try? fm.contentsOfDirectory(
                at: folderURL,
                includingPropertiesForKeys: resourceKeys,
                options: [.skipsHiddenFiles]
            )) ?? []
        }

        var grouped: [String: (baseKey: String, relativeFolder: String, variants: [ImageVariant])] = [:]

        for url in fileURLs {
            guard let values = try? url.resourceValues(forKeys: keySet),
                  values.isRegularFile == true
            else { continue }

            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }

            let filename = url.lastPathComponent
            let (baseKey, kind) = parseName(filename)
            let relFolder = includeSubfolders ? relativeFolderPath(of: url, relativeTo: folderURL) : ""
            let fileSize = Int64(values.fileSize ?? 0)
            let modDate = values.contentModificationDate ?? .distantPast
            let tags = readFinderTags(url: url, tagNames: values.tagNames)
            let (w, h) = readPixelDimensions(url: url)

            let variant = ImageVariant(
                url: url,
                filename: filename,
                baseKey: baseKey,
                relativeFolder: relFolder,
                kind: kind,
                fileSize: fileSize,
                pixelWidth: w,
                pixelHeight: h,
                modifiedDate: modDate,
                tags: tags
            )
            let gKey = variant.groupID
            if grouped[gKey] != nil {
                grouped[gKey]!.variants.append(variant)
            } else {
                grouped[gKey] = (baseKey: baseKey, relativeFolder: relFolder, variants: [variant])
            }
        }

        return grouped.values.map { entry in
            let sorted = entry.variants.sorted { lhs, rhs in
                if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
                return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
            }
            return ImageGroup(baseKey: entry.baseKey, relativeFolder: entry.relativeFolder, variants: sorted)
        }
        .sorted { $0.id.localizedStandardCompare($1.id) == .orderedAscending }
    }
}
