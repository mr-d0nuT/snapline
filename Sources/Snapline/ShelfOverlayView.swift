import SnaplineCore
import SwiftUI

struct ShelfCardRectKey: PreferenceKey {
    static var defaultValue: [UUID: CGRect] = [:]
    static func reduce(value: inout [UUID: CGRect], nextValue: () -> [UUID: CGRect]) {
        value.merge(nextValue()) { $1 }
    }
}

struct ShelfDropRectKey: PreferenceKey {
    static var defaultValue: CGRect = .zero
    static func reduce(value: inout CGRect, nextValue: () -> CGRect) { value = nextValue() }
}

/// Interactive desktop overlay displaying the luminous Snapline horizon,
/// freely draggable overlapping cards, and dynamic drag-drop zone.
struct ShelfOverlayView: View {
    @ObservedObject var model: SnaplineAppModel
    @State private var localDropTargeted = false

    private var showsDropZone: Bool {
        ShelfGeometry.shouldShowDropTarget(
            shelfVisible: model.shelfVisible,
            dragInProgress: model.externalDragActive || localDropTargeted
        )
    }

    var body: some View {
        GeometryReader { geo in
            let width = geo.size.width
            ZStack(alignment: .topLeading) {
                HorizonLineView(sag: 12)
                    .frame(height: 44)

                ForEach(model.filteredActiveItems) { item in
                    let centerX = width * item.layout.x
                    let anchorY = ShelfGeometry.lineY(atX: centerX, totalWidth: width, baseTop: 12, maxSag: 12)
                    ShelfItemCard(item: item, model: model, compact: true, containerWidth: width)
                        .position(x: centerX, y: anchorY + 96)
                        .zIndex(model.draggingItemID == item.id ? 100_000 : Double(item.layout.zOrder))
                }

                if model.filteredActiveItems.isEmpty && !showsDropZone {
                    Text("Drag files, links, or app windows onto Snapline")
                        .font(.system(size: 12, weight: .medium, design: .rounded))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 7)
                        .snapGlass(cornerRadius: 20)
                        .position(x: width / 2, y: 66)
                }

                // Dynamic dashed drop zone shown only during an external drag.
                dropTargetView
                    .opacity(showsDropZone ? 1 : 0)
                    .scaleEffect(showsDropZone ? 1 : 0.96)
                    .animation(.easeOut(duration: 0.16), value: showsDropZone)
                    .position(x: width / 2, y: 74)
            }
            .coordinateSpace(name: "snaplineShelf")
            .offset(y: model.shelfVisible ? 0 : -(geo.size.height + 24))
            .animation(
                model.shelfVisible ? .spring(response: 0.4, dampingFraction: 0.84) : .easeIn(duration: 0.2),
                value: model.shelfVisible
            )
        }
        .onPreferenceChange(ShelfCardRectKey.self) { model.cardHitRects = $0 }
        .onPreferenceChange(ShelfDropRectKey.self) { model.dropTargetRect = $0 }
        .preferredColorScheme(model.colorScheme)
    }

    private var dropTargetView: some View {
        let active = localDropTargeted || model.externalDragHighlighted
        return HStack(spacing: 10) {
            Image(systemName: "pin.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(SnapTheme.accent)
            Text("DROP TO HANG ON SNAPLINE")
                .font(.system(size: 11, weight: .bold, design: .monospaced))
                .tracking(0.8)
        }
        .padding(.horizontal, 22)
        .padding(.vertical, 14)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .stroke(
                    active ? SnapTheme.accent : Color.primary.opacity(0.65),
                    style: StrokeStyle(lineWidth: active ? 2.4 : 1.3, dash: [7, 5])
                )
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ShelfDropRectKey.self, value: proxy.frame(in: .named("snaplineShelf")))
            }
        )
        .onDrop(of: [.fileURL, .image, .url, .plainText], isTargeted: $localDropTargeted) { providers in
            model.acceptDrop(providers)
        }
    }
}

/// Reusable card rendered both on the floating desktop shelf and inside the Workspace.
struct ShelfItemCard: View {
    let item: SnapItem
    @ObservedObject var model: SnaplineAppModel
    var compact: Bool = false
    var containerWidth: CGFloat = 1000

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var hovering = false
    @State private var dragOffset: CGSize = .zero

    private var preview: NSImage? { model.previewImage(for: item) }
    private var size: ShelfGeometry.CardSize {
        if let preview {
            return ShelfGeometry.cardSize(forAspectWidth: preview.size.width, height: preview.size.height, compact: compact)
        }
        return ShelfGeometry.cardSize(forAspectWidth: 16, height: 10, compact: compact)
    }
    private var itemTag: TagCategory? { model.tag(for: item) }
    private var isSelected: Bool { model.selectedIDs.contains(item.id) }
    private var canMarkup: Bool { [.screenshot, .image, .appWindow].contains(item.kind) && model.previewImage(for: item) != nil }
    private var canTrim: Bool { item.kind == .recording && item.fileURL != nil }

    var body: some View {
        VStack(spacing: -8) {
            // Minimalist geometric clamp.
            RoundedRectangle(cornerRadius: 4, style: .continuous)
                .fill(item.pinned ? AnyShapeStyle(SnapTheme.accentAmber) : AnyShapeStyle(SnapTheme.accent))
                .frame(width: 24, height: 16)
                .overlay {
                    Capsule().fill(Color.black.opacity(0.35)).frame(width: 10, height: 2.2)
                }
                .zIndex(2)

            VStack(spacing: 0) {
                cardContent
                    .frame(width: size.width, height: size.height - 28)
                    .clipped()

                // Action footer bar tinted by tag color when assigned.
                HStack(spacing: 6) {
                    Text(item.title)
                        .font(.system(size: compact ? 10 : 11, weight: .semibold))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    if item.meetingPlatform != nil {
                        Image(systemName: "video.fill")
                            .font(.system(size: 9))
                    }
                    if item.reminder != nil {
                        Image(systemName: "bell.fill")
                            .font(.system(size: 9))
                    }
                    Button {
                        model.archive([item.id])
                    } label: {
                        Text("Done")
                            .font(.system(size: 9.5, weight: .bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color.black.opacity(0.14), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
                .foregroundStyle(itemTag.map { SnapTheme.contrastingInk(for: $0.colorHex) } ?? Color.primary)
                .padding(.horizontal, 8)
                .frame(height: 28)
                .background(itemTag.map { Color(rgbHex: $0.colorHex, opacity: 0.88) } ?? Color.primary.opacity(0.06))
            }
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .snapGlass(cornerRadius: 12, selected: hovering || isSelected)
            .overlay(alignment: .topTrailing) {
                if isSelected {
                    Image(systemName: "checkmark.circle.fill")
                        .symbolRenderingMode(.palette)
                        .foregroundStyle(.white, SnapTheme.accent)
                        .font(.system(size: 16, weight: .semibold))
                        .padding(6)
                        .allowsHitTesting(false)
                }
            }
        }
        .offset(x: dragOffset.width, y: 0)
        .rotationEffect(
            .degrees(reduceMotion ? 0 : (item.layout.tilt + Double(dragOffset.width / 28).clamped(to: -5...5))),
            anchor: .top
        )
        .scaleEffect(hovering ? 1.03 : 1.0)
        .animation(.easeOut(duration: 0.14), value: hovering)
        .onHover { hovering = $0 }
        .onTapGesture {
            let flags = NSEvent.modifierFlags
            if flags.contains(.shift) || flags.contains(.command) {
                model.toggleSelection(item.id)
            } else if isSelected && model.selectedIDs.count > 1 {
                model.clearSelection()
            } else {
                model.clearSelection()
                model.open(item)
            }
        }
        .gesture(
            DragGesture(minimumDistance: 6)
                .onChanged { value in
                    model.draggingItemID = item.id
                    dragOffset = value.translation
                }
                .onEnded { value in
                    let deltaNormalized = Double(value.translation.width / max(containerWidth, 1))
                    model.placeItem(item.id, normalizedX: item.layout.x + deltaNormalized)
                    dragOffset = .zero
                    model.draggingItemID = nil
                }
        )
        .contextMenu {
            let groupIDs = isSelected && model.selectedIDs.count > 1 ? Array(model.selectedIDs) : [item.id]
            Button(L("Open Source")) { model.open(item) }
            Button(L("Copy")) { model.copy(item) }
            if canMarkup {
                Button(L("Markup…")) { model.markupItem = item }
            }
            if canTrim {
                Button(L("Trim Video…")) { model.trimItem = item }
            }
            Button(item.pinned ? L("Unpin") : L("Pin")) {
                model.togglePin(groupIDs, pinned: !item.pinned)
            }
            Button(L("Edit…")) { model.editingItem = item }
            Divider()
            if !model.tags.isEmpty {
                Menu(L("Tag")) {
                    Button(L("None")) { model.assignTag(nil, to: groupIDs) }
                    Divider()
                    ForEach(model.tags) { tag in
                        Button(tag.name) { model.assignTag(tag.id, to: groupIDs) }
                    }
                }
            }
            Button(L("Mark Done")) { model.archive(groupIDs) }
            Button(L("Delete"), role: .destructive) { model.delete(groupIDs) }
        }
        .background(
            GeometryReader { proxy in
                Color.clear.preference(key: ShelfCardRectKey.self, value: [item.id: proxy.frame(in: .named("snaplineShelf"))])
            }
        )
    }

    @ViewBuilder
    private var cardContent: some View {
        if item.kind == .secret {
            VStack(spacing: 8) {
                Image(systemName: "key.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(SnapTheme.accentAmber)
                Text("••••••••")
                    .font(.system(size: 16, weight: .bold, design: .monospaced))
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Color.black.opacity(0.08))
        } else if let preview {
            Image(nsImage: preview)
                .resizable()
                .interpolation(.high)
                .aspectRatio(contentMode: item.kind == .document ? .fit : .fill)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Color.white.opacity(0.9))
        } else {
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 5) {
                    Image(systemName: symbol(for: item.kind))
                        .foregroundStyle(SnapTheme.accent)
                    Text(item.displayDomain ?? item.kind.rawValue.capitalized)
                        .font(.system(size: 9.5, weight: .semibold, design: .monospaced))
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Text(item.body.isEmpty ? item.title : item.body)
                    .font(.system(size: item.kind == .code ? 9 : 10.5, design: item.kind == .code ? .monospaced : .default))
                    .foregroundStyle(.primary.opacity(0.85))
                    .lineLimit(4)
                Spacer(minLength: 0)
            }
            .padding(10)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background(
                ZStack {
                    SnapTheme.paperLight
                    if let grain = SnapTheme.paperGrain {
                        Image(nsImage: grain).resizable(resizingMode: .tile).opacity(0.28).blendMode(.multiply)
                    }
                }
            )
        }
    }

    private func symbol(for kind: SnapKind) -> String {
        switch kind {
        case .screenshot, .image: return "photo"
        case .recording: return "play.rectangle.fill"
        case .note: return "note.text"
        case .code: return "chevron.left.forwardslash.chevron.right"
        case .webPage: return "globe"
        case .meeting: return "video.fill"
        case .document: return "doc.text.fill"
        case .appWindow: return "macwindow"
        case .idea: return "lightbulb.fill"
        case .reminder: return "bell.fill"
        case .secret: return "key.fill"
        }
    }
}

private extension Comparable {
    func clamped(to range: ClosedRange<Self>) -> Self {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
