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

struct ImageVariant: Identifiable, Hashable {
    let url: URL
    let filename: String
    let baseKey: String
    let kind: VariantKind
    let fileSize: Int64
    let pixelWidth: Int
    let pixelHeight: Int

    var id: URL { url }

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
    var variants: [ImageVariant] // sorted ascending by VariantKind (.original, .x, .u)

    var id: String { baseKey }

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

    static func scanFolder(_ folderURL: URL) -> [ImageGroup] {
        let fm = FileManager.default
        guard let contents = try? fm.contentsOfDirectory(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return []
        }

        var grouped: [String: [ImageVariant]] = [:]

        for url in contents {
            guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
                  values.isRegularFile == true
            else { continue }

            let ext = url.pathExtension.lowercased()
            guard supportedExtensions.contains(ext) else { continue }

            let filename = url.lastPathComponent
            let (baseKey, kind) = parseName(filename)
            let fileSize = Int64(values.fileSize ?? 0)
            let (w, h) = readPixelDimensions(url: url)

            let variant = ImageVariant(
                url: url,
                filename: filename,
                baseKey: baseKey,
                kind: kind,
                fileSize: fileSize,
                pixelWidth: w,
                pixelHeight: h
            )
            grouped[baseKey, default: []].append(variant)
        }

        return grouped.map { key, variants in
            let sorted = variants.sorted { lhs, rhs in
                if lhs.kind != rhs.kind { return lhs.kind < rhs.kind }
                return lhs.filename.localizedStandardCompare(rhs.filename) == .orderedAscending
            }
            return ImageGroup(baseKey: key, variants: sorted)
        }
        .sorted { $0.baseKey.localizedStandardCompare($1.baseKey) == .orderedAscending }
    }
}
