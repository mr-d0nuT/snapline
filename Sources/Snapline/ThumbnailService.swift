import AppKit
import AVFoundation
import ImageIO
import LinkPresentation
import PDFKit
import QuickLookThumbnailing
import UniformTypeIdentifiers

/// Unified async media & preview generator covering images, PDFs, Office/iWork
/// documents, screen recordings, and live web link metadata.
enum ThumbnailService {
    static let maxPreviewDimension: CGFloat = 960

    static let quickLookExtensions: Set<String> = [
        "doc", "docm", "docx", "dot", "dotx",
        "ppt", "pptm", "pptx", "pps", "ppsx",
        "xls", "xlsm", "xlsx", "csv",
        "pages", "key", "numbers", "rtf", "rtfd"
    ]

    static let videoExtensions: Set<String> = ["mov", "mp4", "m4v", "webm"]

    static func generatePreviewPNG(for fileURL: URL) async -> Data? {
        let ext = fileURL.pathExtension.lowercased()
        if ext == "pdf" {
            return renderPDFPage(url: fileURL, maxWidth: 760)
        }
        if videoExtensions.contains(ext) {
            return await renderVideoFrame(url: fileURL, maxPixel: maxPreviewDimension)
        }
        if quickLookExtensions.contains(ext) {
            if let qlData = await renderQuickLook(url: fileURL, maxSide: maxPreviewDimension) {
                return qlData
            }
        }
        if let cgData = downscaledImagePNG(url: fileURL, maxPixel: Int(maxPreviewDimension)) {
            return cgData
        }
        return await renderQuickLook(url: fileURL, maxSide: maxPreviewDimension)
    }

    static func normalizePNG(_ data: Data, maxPixel: Int = Int(maxPreviewDimension)) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return data }
        return encodePNG(cg)
    }

    static func renderPDFPage(url: URL, maxWidth: CGFloat) -> Data? {
        guard let document = PDFDocument(url: url), let page = document.page(at: 0) else { return nil }
        let box = page.bounds(for: .mediaBox)
        let scale = maxWidth / max(box.width, 1)
        let size = NSSize(width: max(1, box.width * scale), height: max(1, box.height * scale))
        let image = page.thumbnail(of: size, for: .mediaBox)
        return image.pngData()
    }

    static func renderVideoFrame(url: URL, maxPixel: CGFloat) async -> Data? {
        let asset = AVURLAsset(url: url)
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        generator.maximumSize = CGSize(width: maxPixel, height: maxPixel)
        return await withCheckedContinuation { continuation in
            generator.generateCGImageAsynchronously(for: .zero) { cg, _, _ in
                continuation.resume(returning: cg.flatMap(encodePNG))
            }
        }
    }

    static func renderQuickLook(url: URL, maxSide: CGFloat) async -> Data? {
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxSide, height: maxSide),
            scale: 2.0,
            representationTypes: [.thumbnail, .lowQualityThumbnail]
        )
        request.iconMode = false
        return await withCheckedContinuation { continuation in
            QLThumbnailGenerator.shared.generateBestRepresentation(for: request) { rep, _ in
                continuation.resume(returning: rep?.nsImage.pngData())
            }
        }
    }

    static func fetchWebMetadata(for url: URL) async -> (title: String?, imagePNG: Data?) {
        let provider = LPMetadataProvider()
        provider.timeout = 10
        guard let metadata = try? await provider.startFetchingMetadata(for: url) else {
            return (nil, nil)
        }
        var imageData: Data?
        if let itemProvider = metadata.imageProvider ?? metadata.iconProvider {
            imageData = await loadImagePNG(from: itemProvider)
        }
        return (metadata.title, imageData)
    }

    private static func downscaledImagePNG(url: URL, maxPixel: Int) -> Data? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel
        ]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        return encodePNG(cg)
    }

    private static func loadImagePNG(from provider: NSItemProvider) async -> Data? {
        await withCheckedContinuation { continuation in
            provider.loadObject(ofClass: NSImage.self) { object, _ in
                let data = (object as? NSImage)?.pngData()
                continuation.resume(returning: data)
            }
        }
    }

    private static func encodePNG(_ cg: CGImage) -> Data? {
        let bitmap = NSBitmapImageRep(cgImage: cg)
        return bitmap.representation(using: .png, properties: [:])
    }
}

extension NSImage {
    func pngData() -> Data? {
        guard let tiff = tiffRepresentation, let rep = NSBitmapImageRep(data: tiff) else { return nil }
        return rep.representation(using: .png, properties: [:])
    }
}
