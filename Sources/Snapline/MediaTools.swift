import AppKit
import AVFoundation
import AVKit
import SnaplineCore
import SwiftUI

// MARK: - Inline Video Trim (AVKit + AVFoundation)

struct VideoTrimSheet: View {
    @ObservedObject var model: SnaplineAppModel
    let item: SnapItem
    @Environment(\.dismiss) private var dismiss

    @State private var player: AVPlayer?
    @State private var durationSeconds: Double = 1
    @State private var startSeconds: Double = 0
    @State private var endSeconds: Double = 1
    @State private var exporting = false
    @State private var exportError: String?

    private var videoURL: URL? { item.fileURL }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Label(L("Trim Video"), systemImage: "scissors")
                    .font(.title3.bold())
                Spacer()
                Text(formatTime(max(0, endSeconds - startSeconds)))
                    .font(.system(size: 12, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.secondary)
            }

            if let player {
                VideoPlayer(player: player)
                    .frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                RoundedRectangle(cornerRadius: 10)
                    .fill(Color.primary.opacity(0.06))
                    .frame(height: 240)
                    .overlay(Text(L("Video file could not be loaded.")).foregroundStyle(.secondary))
            }

            VStack(spacing: 8) {
                HStack {
                    Text(L("Start")).frame(width: 48, alignment: .leading).font(.caption)
                    Slider(value: $startSeconds, in: 0...max(0.1, endSeconds - 0.1))
                        .onChange(of: startSeconds) { _, val in
                            player?.seek(to: CMTime(seconds: val, preferredTimescale: 600))
                        }
                    Text(formatTime(startSeconds)).font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
                }
                HStack {
                    Text(L("End")).frame(width: 48, alignment: .leading).font(.caption)
                    Slider(value: $endSeconds, in: min(durationSeconds, startSeconds + 0.1)...max(0.2, durationSeconds))
                        .onChange(of: endSeconds) { _, val in
                            player?.seek(to: CMTime(seconds: val, preferredTimescale: 600))
                        }
                    Text(formatTime(endSeconds)).font(.caption.monospacedDigit()).frame(width: 48, alignment: .trailing)
                }
            }

            if let exportError {
                Text(exportError).font(.caption).foregroundStyle(.red)
            }

            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }
                Button {
                    Task { await exportTrimmed() }
                } label: {
                    if exporting {
                        ProgressView().controlSize(.small)
                    } else {
                        Text(L("Save Trimmed Copy"))
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(SnapTheme.accent)
                .disabled(exporting || videoURL == nil || (endSeconds - startSeconds) < 0.1)
            }
        }
        .padding(20)
        .frame(width: 560)
        .task { await loadVideo() }
    }

    private func loadVideo() async {
        guard let url = videoURL, FileManager.default.fileExists(atPath: url.path) else { return }
        let asset = AVURLAsset(url: url)
        let loaded = (try? await asset.load(.duration)).map { CMTimeGetSeconds($0) } ?? 1
        let safeDuration = loaded.isFinite && loaded > 0 ? loaded : 1
        durationSeconds = safeDuration
        startSeconds = 0
        endSeconds = safeDuration
        player = AVPlayer(playerItem: AVPlayerItem(asset: asset))
    }

    private func exportTrimmed() async {
        guard let url = videoURL else { return }
        exporting = true
        exportError = nil
        defer { exporting = false }

        let asset = AVURLAsset(url: url)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            exportError = L("Could not start video exporter.")
            return
        }

        let trimmedDir = model.dataDirectory.appendingPathComponent("Trimmed", isDirectory: true)
        try? FileManager.default.createDirectory(at: trimmedDir, withIntermediateDirectories: true)
        let ext = url.pathExtension.lowercased() == "mp4" ? "mp4" : "mov"
        let outputURL = trimmedDir.appendingPathComponent("\(UUID().uuidString).\(ext)")

        session.outputURL = outputURL
        session.outputFileType = ext == "mp4" ? .mp4 : .mov
        let start = CMTime(seconds: startSeconds, preferredTimescale: 600)
        let length = CMTime(seconds: max(0.1, endSeconds - startSeconds), preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: start, duration: length)

        await session.export()

        if session.status == .completed {
            await model.replaceVideoFile(for: item, with: outputURL)
            dismiss()
        } else {
            exportError = session.error?.localizedDescription ?? L("Export failed.")
        }
    }

    private func formatTime(_ seconds: Double) -> String {
        let clamped = max(0, Int(seconds.rounded()))
        return String(format: "%d:%02d", clamped / 60, clamped % 60)
    }
}

// MARK: - Inline Markup & Annotation Editor

enum MarkupTool: String, CaseIterable, Identifiable {
    case pen, highlighter, arrow, rectangle, ellipse, text
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .pen: return "pencil.tip"
        case .highlighter: return "highlighter"
        case .arrow: return "arrow.up.right"
        case .rectangle: return "rectangle"
        case .ellipse: return "oval"
        case .text: return "textformat"
        }
    }
}

struct MarkupStroke: Identifiable {
    let id = UUID()
    let tool: MarkupTool
    let colorHex: UInt32
    let lineWidth: CGFloat
    var points: [CGPoint]
    var text: String = ""
}

struct MarkupSheet: View {
    @ObservedObject var model: SnaplineAppModel
    let item: SnapItem
    @Environment(\.dismiss) private var dismiss

    @State private var tool: MarkupTool = .pen
    @State private var selectedHex: UInt32 = 0xEF4444
    @State private var lineWidth: CGFloat = 4
    @State private var strokes: [MarkupStroke] = []
    @State private var activeStroke: MarkupStroke?
    @State private var stampText = "Note"
    @State private var canvasSize: CGSize = CGSize(width: 600, height: 380)

    private let colors: [UInt32] = [0xEF4444, 0xF59E0B, 0x22C55E, 0x0EA5E9, 0xFFFFFF, 0x0F172A]

    private var baseImage: NSImage? {
        if let url = item.fileURL, let img = NSImage(contentsOf: url) { return img }
        return model.previewImage(for: item)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Label(L("Markup"), systemImage: "pencil.and.outline")
                    .font(.title3.bold())
                Spacer()
                ForEach(MarkupTool.allCases) { candidate in
                    Button {
                        tool = candidate
                    } label: {
                        Image(systemName: candidate.symbol)
                            .frame(width: 28, height: 26)
                            .background(tool == candidate ? SnapTheme.accent.opacity(0.22) : Color.clear,
                                        in: RoundedRectangle(cornerRadius: 6, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    .help(candidate.rawValue.capitalized)
                }
            }

            HStack(spacing: 10) {
                ForEach(colors, id: \.self) { hex in
                    Button { selectedHex = hex } label: {
                        Circle()
                            .fill(Color(rgbHex: hex))
                            .frame(width: 18, height: 18)
                            .overlay(
                                Circle().stroke(Color.primary.opacity(selectedHex == hex ? 0.9 : 0.2),
                                                lineWidth: selectedHex == hex ? 2.2 : 0.8)
                            )
                    }
                    .buttonStyle(.plain)
                }
                Divider().frame(height: 16)
                Slider(value: $lineWidth, in: 2...14).frame(width: 110)
                if tool == .text {
                    TextField(L("Text stamp…"), text: $stampText)
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 150)
                }
                Spacer()
                Button(L("Undo Stroke")) { _ = strokes.popLast() }
                    .disabled(strokes.isEmpty)
                Button(L("Clear")) { strokes.removeAll() }
                    .disabled(strokes.isEmpty)
            }

            if let image = baseImage {
                GeometryReader { geo in
                    let fitted = fitSize(image.size, inside: geo.size)
                    ZStack {
                        Image(nsImage: image)
                            .resizable()
                            .interpolation(.high)
                            .frame(width: fitted.width, height: fitted.height)

                        Canvas { context, _ in
                            for stroke in strokes + (activeStroke.map { [$0] } ?? []) {
                                render(stroke, in: &context)
                            }
                        }
                        .frame(width: fitted.width, height: fitted.height)
                        .contentShape(Rectangle())
                        .gesture(
                            DragGesture(minimumDistance: 0)
                                .onChanged { value in
                                    if tool == .text {
                                        activeStroke = MarkupStroke(
                                            tool: .text,
                                            colorHex: selectedHex,
                                            lineWidth: lineWidth,
                                            points: [value.location],
                                            text: stampText
                                        )
                                        return
                                    }
                                    if var current = activeStroke {
                                        if tool == .pen || tool == .highlighter {
                                            current.points.append(value.location)
                                        } else {
                                            current.points = [current.points[0], value.location]
                                        }
                                        activeStroke = current
                                    } else {
                                        activeStroke = MarkupStroke(
                                            tool: tool,
                                            colorHex: selectedHex,
                                            lineWidth: tool == .highlighter ? lineWidth * 3.2 : lineWidth,
                                            points: [value.startLocation, value.location]
                                        )
                                    }
                                }
                                .onEnded { _ in
                                    if let activeStroke { strokes.append(activeStroke) }
                                    activeStroke = nil
                                }
                        )
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .onAppear { canvasSize = fitted }
                    .onChange(of: geo.size) { _, newSize in canvasSize = fitSize(image.size, inside: newSize) }
                }
                .frame(height: 390)
                .background(Color.black.opacity(0.08), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            } else {
                Text(L("No image available to annotate."))
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, minHeight: 200)
            }

            HStack {
                Spacer()
                Button(L("Cancel")) { dismiss() }
                Button(L("Save Markup")) {
                    saveAnnotatedImage()
                    dismiss()
                }
                .buttonStyle(.borderedProminent)
                .tint(SnapTheme.accent)
                .disabled(baseImage == nil || strokes.isEmpty)
            }
        }
        .padding(20)
        .frame(width: 680)
    }

    private func render(_ stroke: MarkupStroke, in context: inout GraphicsContext) {
        guard let first = stroke.points.first else { return }
        let alpha = stroke.tool == .highlighter ? 0.36 : 1.0
        let color = Color(rgbHex: stroke.colorHex, opacity: alpha)
        let style = StrokeStyle(lineWidth: stroke.lineWidth, lineCap: .round, lineJoin: .round)

        switch stroke.tool {
        case .pen, .highlighter:
            var path = Path()
            path.move(to: first)
            for pt in stroke.points.dropFirst() { path.addLine(to: pt) }
            context.stroke(path, with: .color(color), style: style)
        case .rectangle:
            guard let last = stroke.points.last else { return }
            let rect = CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                              width: abs(last.x - first.x), height: abs(last.y - first.y))
            context.stroke(Path(rect), with: .color(color), style: style)
        case .ellipse:
            guard let last = stroke.points.last else { return }
            let rect = CGRect(x: min(first.x, last.x), y: min(first.y, last.y),
                              width: abs(last.x - first.x), height: abs(last.y - first.y))
            context.stroke(Path(ellipseIn: rect), with: .color(color), style: style)
        case .arrow:
            guard let last = stroke.points.last else { return }
            var path = Path()
            path.move(to: first)
            path.addLine(to: last)
            let angle = atan2(last.y - first.y, last.x - first.x)
            let head: CGFloat = max(12, stroke.lineWidth * 3.2)
            path.move(to: last)
            path.addLine(to: CGPoint(x: last.x - head * cos(angle - .pi / 6), y: last.y - head * sin(angle - .pi / 6)))
            path.move(to: last)
            path.addLine(to: CGPoint(x: last.x - head * cos(angle + .pi / 6), y: last.y - head * sin(angle + .pi / 6)))
            context.stroke(path, with: .color(color), style: style)
        case .text:
            let resolved = context.resolve(Text(stroke.text)
                .font(.system(size: max(16, stroke.lineWidth * 4.5), weight: .bold))
                .foregroundColor(color))
            context.draw(resolved, at: first, anchor: .topLeading)
        }
    }

    private func saveAnnotatedImage() {
        guard let image = baseImage else { return }
        let renderView = ZStack {
            Image(nsImage: image)
                .resizable()
                .frame(width: canvasSize.width, height: canvasSize.height)
            Canvas { context, _ in
                for stroke in strokes { render(stroke, in: &context) }
            }
            .frame(width: canvasSize.width, height: canvasSize.height)
        }
        let renderer = ImageRenderer(content: renderView)
        renderer.scale = 2.0
        guard let cg = renderer.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        guard let png = rep.representation(using: .png, properties: [:]) else { return }
        model.replacePreviewImage(for: item, with: png)
    }

    private func fitSize(_ source: CGSize, inside box: CGSize) -> CGSize {
        guard source.width > 0, source.height > 0, box.width > 0, box.height > 0 else { return box }
        let scale = min(box.width / source.width, box.height / source.height)
        return CGSize(width: source.width * scale, height: source.height * scale)
    }
}
