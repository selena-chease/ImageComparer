import SwiftUI
import AppKit

// MARK: - Interactive Scroll/Magnify Host

/// Captures scroll-wheel / pinch zoom & drag pan smoothly on macOS.
struct ZoomPanGestureOverlay: NSViewRepresentable {
    var onZoomBy: (CGFloat) -> Void
    var onDragDelta: (CGSize) -> Void
    var onDoubleClick: () -> Void

    func makeNSView(context: Context) -> GestureCaptureNSView {
        let view = GestureCaptureNSView()
        view.onZoomBy = onZoomBy
        view.onDragDelta = onDragDelta
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ nsView: GestureCaptureNSView, context: Context) {
        nsView.onZoomBy = onZoomBy
        nsView.onDragDelta = onDragDelta
        nsView.onDoubleClick = onDoubleClick
    }
}

final class GestureCaptureNSView: NSView {
    var onZoomBy: ((CGFloat) -> Void)?
    var onDragDelta: ((CGSize) -> Void)?
    var onDoubleClick: (() -> Void)?

    private var lastDragPoint: NSPoint?

    override var acceptsFirstResponder: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        return self
    }

    override func magnify(with event: NSEvent) {
        let factor = 1.0 + event.magnification
        onZoomBy?(factor)
    }

    override func scrollWheel(with event: NSEvent) {
        if event.modifierFlags.contains(.option) || event.modifierFlags.contains(.command) {
            let delta = event.scrollingDeltaY
            let factor = 1.0 + (delta * 0.012)
            onZoomBy?(max(0.75, min(1.35, factor)))
        } else {
            // Smooth two-finger pan when zoomed
            let dx = event.scrollingDeltaX
            let dy = event.scrollingDeltaY
            if dx != 0 || dy != 0 {
                onDragDelta?(CGSize(width: dx, height: dy))
            }
        }
    }

    override func mouseDown(with event: NSEvent) {
        if event.clickCount == 2 {
            onDoubleClick?()
            return
        }
        lastDragPoint = convert(event.locationInWindow, from: nil)
    }

    override func mouseDragged(with event: NSEvent) {
        let pt = convert(event.locationInWindow, from: nil)
        if let prev = lastDragPoint {
            let dx = pt.x - prev.x
            // AppKit y grows upward; SwiftUI y grows downward
            let dy = -(pt.y - prev.y)
            onDragDelta?(CGSize(width: dx, height: dy))
        }
        lastDragPoint = pt
    }

    override func mouseUp(with event: NSEvent) {
        lastDragPoint = nil
    }
}

// MARK: - Single Image Pane (Side-by-Side)

struct ImagePaneView: View {
    let title: String
    let group: ImageGroup
    let variant: ImageVariant?
    let image: NSImage?
    let isPreferred: Bool
    let zoomScale: CGFloat
    let panOffset: CGSize
    let deleteShortcutHint: String

    let onSelectVariant: (ImageVariant) -> Void
    let onChangeType: (VariantKind) -> Void
    let onDelete: () -> Void
    let onReveal: () -> Void
    let onZoomBy: (CGFloat) -> Void
    let onPanDelta: (CGSize) -> Void
    let onToggleZoom: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            paneHeader
            Divider()
            imageCanvas
            Divider()
            paneFooter
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }

    private var paneHeader: some View {
        HStack(spacing: 8) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(.secondary)
                .textCase(.uppercase)

            // Variant switcher pills when multiple variants exist in this group
            if group.variants.count > 1 {
                HStack(spacing: 4) {
                    ForEach(group.variants) { v in
                        let isSelected = v.url == variant?.url
                        Button {
                            onSelectVariant(v)
                        } label: {
                            HStack(spacing: 3) {
                                Text(v.kind.badgeText)
                                if v.url == group.preferredVariant?.url {
                                    Image(systemName: "star.fill")
                                        .font(.system(size: 8))
                                }
                            }
                            .font(.caption.weight(isSelected ? .semibold : .regular))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 3)
                            .background(
                                RoundedRectangle(cornerRadius: 5)
                                    .fill(isSelected ? variantTint(v.kind) : Color.secondary.opacity(0.14))
                            )
                            .foregroundStyle(isSelected ? .white : .primary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            } else if let v = variant {
                variantBadge(v.kind, preferred: isPreferred)
            }

            Spacer()

            if let v = variant {
                Button {
                    onReveal()
                } label: {
                    Image(systemName: "folder")
                        .font(.system(size: 12))
                }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")

                Button {
                    onChangeType(.u)
                } label: {
                    Text("Change to U")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.teal)
                .controlSize(.small)
                .fixedSize()
                .disabled(v.kind == .u)
                .help("Rename this file to U variant")

                Button {
                    onChangeType(.x)
                } label: {
                    Text("Change to X")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.indigo)
                .controlSize(.small)
                .fixedSize()
                .disabled(v.kind == .x)
                .help("Rename this file to X variant")

                Button(role: .destructive) {
                    onDelete()
                } label: {
                    Label("Trash \(deleteShortcutHint)", systemImage: "trash")
                        .font(.caption.weight(.medium))
                }
                .buttonStyle(.bordered)
                .tint(.red)
                .controlSize(.small)
                .fixedSize()
                .help("Move this variant to Trash (\(deleteShortcutHint))")
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .background(.bar)
    }

    private var imageCanvas: some View {
        GeometryReader { geo in
            ZStack {
                Color(red: 0.11, green: 0.115, blue: 0.125)

                if let image = image {
                    Image(nsImage: image)
                        .resizable()
                        .interpolation(.high)
                        .aspectRatio(contentMode: .fit)
                        .frame(width: geo.size.width, height: geo.size.height)
                        .scaleEffect(zoomScale)
                        .offset(
                            x: panOffset.width * geo.size.width * (zoomScale > 1 ? 1 : 0),
                            y: panOffset.height * geo.size.height * (zoomScale > 1 ? 1 : 0)
                        )
                        .clipped()
                } else if variant != nil {
                    ProgressView()
                        .controlSize(.regular)
                } else {
                    VStack(spacing: 8) {
                        Image(systemName: "photo.badge.plus")
                            .font(.system(size: 28))
                            .foregroundStyle(.secondary)
                        Text("No second variant")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                }

                // Transparent native gesture layer for pinch/scroll zoom & drag pan
                ZoomPanGestureOverlay(
                    onZoomBy: onZoomBy,
                    onDragDelta: { delta in
                        guard geo.size.width > 0, geo.size.height > 0 else { return }
                        onPanDelta(CGSize(
                            width: delta.width / geo.size.width,
                            height: delta.height / geo.size.height
                        ))
                    },
                    onDoubleClick: onToggleZoom
                )
            }
            .clipped()
        }
    }

    private var paneFooter: some View {
        HStack(spacing: 10) {
            if let v = variant {
                Text(v.filename)
                    .font(.caption.monospaced())
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .textSelection(.enabled)

                Spacer()

                Text(v.dimensionsText)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                if !v.aspectRatioText.isEmpty {
                    Text("• \(v.aspectRatioText)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                if !v.megapixelsText.isEmpty {
                    Text("• \(v.megapixelsText)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }

                Text("• \(v.fileSizeText)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)

                if !v.tags.isEmpty {
                    HStack(spacing: 4) {
                        ForEach(v.tags, id: \.name) { tag in
                            HStack(spacing: 3) {
                                Circle()
                                    .fill(finderTagColor(tag.colorIndex))
                                    .frame(width: 6, height: 6)
                                Text(tag.name)
                                    .font(.caption2.weight(.medium))
                                    .lineLimit(1)
                            }
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1.5)
                            .background(
                                Capsule()
                                    .fill(finderTagColor(tag.colorIndex).opacity(0.16))
                            )
                        }
                    }
                }
            } else {
                Text("—")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .background(.bar)
    }

    private func variantTint(_ kind: VariantKind) -> Color {
        switch kind {
        case .u: return Color.teal
        case .x: return Color.indigo
        case .original: return Color.gray
        }
    }

    private func variantBadge(_ kind: VariantKind, preferred: Bool) -> some View {
        HStack(spacing: 3) {
            Text(kind.badgeText)
            if preferred {
                Image(systemName: "star.fill")
                    .font(.system(size: 8))
            }
        }
        .font(.caption.weight(.semibold))
        .padding(.horizontal, 8)
        .padding(.vertical, 3)
        .background(RoundedRectangle(cornerRadius: 5).fill(variantTint(kind)))
        .foregroundStyle(.white)
    }
}

// MARK: - Split Curtain Mode

struct SplitCurtainView: View {
    let group: ImageGroup
    let leftVariant: ImageVariant?
    let rightVariant: ImageVariant?
    let leftImage: NSImage?
    let rightImage: NSImage?
    let zoomScale: CGFloat
    let panOffset: CGSize
    @Binding var splitFraction: CGFloat

    let onChangeLeftType: (VariantKind) -> Void
    let onChangeRightType: (VariantKind) -> Void
    let onDeleteLeft: () -> Void
    let onDeleteRight: () -> Void
    let onZoomBy: (CGFloat) -> Void
    let onPanDelta: (CGSize) -> Void
    let onToggleZoom: () -> Void

    var body: some View {
        VStack(spacing: 0) {
            // Compact dual header
            HStack(spacing: 12) {
                if let l = leftVariant {
                    HStack(spacing: 6) {
                        Text("LEFT: \(l.kind.badgeText)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.secondary)
                        Text(variantSummary(l))
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Button {
                            onChangeLeftType(.u)
                        } label: {
                            Text("Change to U")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.teal)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(l.kind == .u)
                        .help("Rename left file to U variant")

                        Button {
                            onChangeLeftType(.x)
                        } label: {
                            Text("Change to X")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.indigo)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(l.kind == .x)
                        .help("Rename left file to X variant")

                        Button(role: .destructive, action: onDeleteLeft) {
                            Label("Trash ⌘1", systemImage: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                        .fixedSize()
                    }
                }
                Spacer()
                if let r = rightVariant {
                    HStack(spacing: 6) {
                        Button(role: .destructive, action: onDeleteRight) {
                            Label("Trash ⌘2", systemImage: "trash")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.red)
                        .controlSize(.small)
                        .fixedSize()

                        Button {
                            onChangeRightType(.u)
                        } label: {
                            Text("Change to U")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.teal)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(r.kind == .u)
                        .help("Rename right file to U variant")

                        Button {
                            onChangeRightType(.x)
                        } label: {
                            Text("Change to X")
                                .font(.caption)
                        }
                        .buttonStyle(.bordered)
                        .tint(.indigo)
                        .controlSize(.small)
                        .fixedSize()
                        .disabled(r.kind == .x)
                        .help("Rename right file to X variant")

                        Text(variantSummary(r))
                            .font(.caption.monospaced())
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text("RIGHT: \(r.kind.badgeText)")
                            .font(.caption.weight(.bold))
                            .foregroundStyle(.teal)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()

            GeometryReader { geo in
                let splitX = max(24, min(geo.size.width - 24, geo.size.width * splitFraction))
                ZStack {
                    Color(red: 0.11, green: 0.115, blue: 0.125)

                    // Right image (full layer underneath)
                    if let rightImage {
                        Image(nsImage: rightImage)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(zoomScale)
                            .offset(
                                x: panOffset.width * geo.size.width * (zoomScale > 1 ? 1 : 0),
                                y: panOffset.height * geo.size.height * (zoomScale > 1 ? 1 : 0)
                            )
                    }

                    // Left image (masked to left of divider)
                    if let leftImage {
                        Image(nsImage: leftImage)
                            .resizable()
                            .interpolation(.high)
                            .aspectRatio(contentMode: .fit)
                            .frame(width: geo.size.width, height: geo.size.height)
                            .scaleEffect(zoomScale)
                            .offset(
                                x: panOffset.width * geo.size.width * (zoomScale > 1 ? 1 : 0),
                                y: panOffset.height * geo.size.height * (zoomScale > 1 ? 1 : 0)
                            )
                            .mask(
                                HStack(spacing: 0) {
                                    Rectangle().frame(width: splitX)
                                    Spacer(minLength: 0)
                                }
                            )
                    }

                    // Gesture capture underneath the draggable handle
                    ZoomPanGestureOverlay(
                        onZoomBy: onZoomBy,
                        onDragDelta: { delta in
                            guard geo.size.width > 0, geo.size.height > 0 else { return }
                            onPanDelta(CGSize(
                                width: delta.width / geo.size.width,
                                height: delta.height / geo.size.height
                            ))
                        },
                        onDoubleClick: onToggleZoom
                    )

                    // Vertical divider line + handle
                    Rectangle()
                        .fill(Color.white.opacity(0.9))
                        .frame(width: 2)
                        .shadow(color: .black.opacity(0.7), radius: 3)
                        .position(x: splitX, y: geo.size.height / 2)
                        .allowsHitTesting(false)

                    Circle()
                        .fill(Color.white)
                        .frame(width: 30, height: 30)
                        .overlay(
                            Image(systemName: "arrow.left.and.right")
                                .font(.system(size: 12, weight: .bold))
                                .foregroundStyle(.black)
                        )
                        .shadow(color: .black.opacity(0.45), radius: 5)
                        .position(x: splitX, y: geo.size.height / 2)
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    guard geo.size.width > 0 else { return }
                                    splitFraction = max(0.03, min(0.97, value.location.x / geo.size.width))
                                }
                        )
                }
                .clipped()
            }
        }
    }

    private func variantSummary(_ v: ImageVariant) -> String {
        if v.aspectRatioText.isEmpty {
            return "\(v.filename) (\(v.dimensionsText), \(v.fileSizeText))"
        }
        return "\(v.filename) (\(v.dimensionsText), \(v.aspectRatioText), \(v.fileSizeText))"
    }
}
