import AppKit
import SnaplineCore
import SwiftUI

extension Color {
    init(rgbHex hex: UInt32, opacity: Double = 1.0) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255.0,
            green: Double((hex >> 8) & 0xFF) / 255.0,
            blue: Double(hex & 0xFF) / 255.0,
            opacity: opacity
        )
    }
}

enum SnapTheme {
    static let accent = Color(rgbHex: 0x0EA5E9)
    static let accentAmber = Color(rgbHex: 0xF59E0B)
    static let paperLight = Color(rgbHex: 0xF6F3EA)
    static let paperDark = Color(rgbHex: 0x1E2530)
    static let inkDark = Color(rgbHex: 0x0F172A)

    /// Accessible ink color for a tag hex background using ITU-R BT.601 luminance.
    static func contrastingInk(for hex: UInt32) -> Color {
        let r = Double((hex >> 16) & 0xFF) / 255.0
        let g = Double((hex >> 8) & 0xFF) / 255.0
        let b = Double(hex & 0xFF) / 255.0
        let luminance = 0.299 * r + 0.587 * g + 0.114 * b
        return luminance < 0.56 ? Color.white.opacity(0.96) : Color.black.opacity(0.88)
    }

    static let tagPalette: [UInt32] = [
        0x0EA5E9, 0x2563EB, 0x4F46E5, 0x7C3AED, 0xA855F7, 0xDB2777,
        0xE11D48, 0xEF4444, 0xF97316, 0xF59E0B, 0xEAB308, 0x84CC16,
        0x22C55E, 0x10B981, 0x14B8A6, 0x06B6D4, 0x38BDF8, 0x60A5FA,
        0x818CF8, 0xC084FC, 0xF472B6, 0xFB7185, 0xFDBA74, 0xFDE047,
        0x334155, 0x475569, 0x64748B, 0x78716C, 0x0F766E, 0x1D4ED8,
        0x6D28D9, 0xBE123C, 0xB45309, 0x15803D, 0x0369A1, 0x111827
    ]

    /// Subtle deterministic archival grain tile drawn completely in memory.
    static let paperGrain: NSImage? = {
        let size = 96
        var buffer = [UInt8](repeating: 0, count: size * size * 4)
        var state: UInt64 = 0x534E_4150_4C49_4E45
        for y in 0..<size {
            for x in 0..<size {
                state = state &* 2862933555777941757 &+ 3037000493
                let speckle = Int((state >> 58) & 0x1F)
                let shade = UInt8(max(220, min(255, 252 - speckle)))
                let offset = (y * size + x) * 4
                buffer[offset] = shade
                buffer[offset + 1] = UInt8(max(216, Int(shade) - 2))
                buffer[offset + 2] = UInt8(max(208, Int(shade) - 5))
                buffer[offset + 3] = 255
            }
        }
        guard let provider = CGDataProvider(data: Data(buffer) as CFData),
              let image = CGImage(
                  width: size,
                  height: size,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: size * 4,
                  space: CGColorSpaceCreateDeviceRGB(),
                  bitmapInfo: CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedLast.rawValue),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: true,
                  intent: .defaultIntent
              ) else { return nil }
        return NSImage(cgImage: image, size: NSSize(width: size, height: size))
    }()
}

struct GlassSurface: ViewModifier {
    var cornerRadius: CGFloat = 14
    var isSelected: Bool = false

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        content
            .background(.ultraThinMaterial, in: shape)
            .overlay {
                shape.strokeBorder(
                    isSelected
                        ? AnyShapeStyle(SnapTheme.accent)
                        : AnyShapeStyle(LinearGradient(
                            colors: [Color.white.opacity(0.45), Color.white.opacity(0.10)],
                            startPoint: .top,
                            endPoint: .bottom
                        )),
                    lineWidth: isSelected ? 2 : 0.8
                )
            }
            .shadow(color: .black.opacity(0.16), radius: 10, y: 5)
    }
}

extension View {
    func snapGlass(cornerRadius: CGFloat = 14, selected: Bool = false) -> some View {
        modifier(GlassSurface(cornerRadius: cornerRadius, isSelected: selected))
    }
}

/// Luminous horizontal clothesline curve matching Snapline's visual identity.
struct HorizonLineView: View {
    var sag: CGFloat = 12

    var body: some View {
        GeometryReader { proxy in
            let w = proxy.size.width
            let path = Path { p in
                p.move(to: CGPoint(x: 0, y: 12))
                p.addQuadCurve(to: CGPoint(x: w, y: 12), control: CGPoint(x: w / 2, y: 12 + sag * 2))
            }
            ZStack {
                path.stroke(Color.black.opacity(0.20), lineWidth: 3.0)
                    .offset(y: 1.5)
                    .blur(radius: 2)
                path.stroke(
                    LinearGradient(
                        colors: [
                            SnapTheme.accent.opacity(0.15),
                            SnapTheme.accent.opacity(0.85),
                            Color.white.opacity(0.95),
                            SnapTheme.accent.opacity(0.85),
                            SnapTheme.accent.opacity(0.15)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 2.0
                )
            }
            .allowsHitTesting(false)
        }
    }
}
