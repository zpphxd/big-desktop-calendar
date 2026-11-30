// Draws the app icon and writes Resources/AppIcon.icns. Run: swift tools/make-icon.swift
import AppKit
import SwiftUI

func hex(_ v: UInt32, _ a: Double = 1) -> Color {
    Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255, blue: Double(v & 0xFF) / 255, opacity: a)
}

/// A white wall-calendar poster with a few stickers, hung on the blue wall.
struct Icon: View {
    var body: some View {
        let ink = hex(0x0D6EB5)
        ZStack {
            RoundedRectangle(cornerRadius: 186, style: .continuous)
                .fill(LinearGradient(colors: [hex(0x3A8FDB), hex(0x1C5BA6)], startPoint: .top, endPoint: .bottom))
                .frame(width: 824, height: 824)
                .shadow(color: .black.opacity(0.28), radius: 18, y: 12)
            VStack(spacing: 10) {
                Text("BIG")
                    .font(.custom("Impact", size: 168))
                    .foregroundStyle(ink)
                grid
            }
            .frame(width: 600, height: 580)
            .background(RoundedRectangle(cornerRadius: 22, style: .continuous).fill(.white)
                .shadow(color: .black.opacity(0.25), radius: 14, y: 8))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(ink.opacity(0.9), lineWidth: 6))
        }
        .frame(width: 1024, height: 1024)
    }

    /// 7 × 4 days with stickers: an orange trip, a pink day, a lime stretch, today in blue, a gold star.
    var grid: some View {
        let cols = 7, rows = 4, cell: CGFloat = 73
        let fills: [Int: Color] = [1: hex(0xFF9A3C), 2: hex(0xFF9A3C), 3: hex(0xFF9A3C), 12: hex(0xFF5FA8),
                                   15: hex(0xA8E83A), 16: hex(0xA8E83A), 25: hex(0x0D6EB5)]
        return VStack(spacing: 0) {
            ForEach(0..<rows, id: \.self) { r in
                HStack(spacing: 0) {
                    ForEach(0..<cols, id: \.self) { c in
                        let i = r * cols + c
                        ZStack {
                            Rectangle().fill(fills[i] ?? (c >= 5 ? hex(0xDCEAF7) : .white))
                            if i == 19 {
                                Image(systemName: "star.fill").font(.system(size: 40, weight: .bold)).foregroundStyle(hex(0xE0A21B))
                            }
                        }
                        .frame(width: cell, height: cell)
                        .overlay(Rectangle().strokeBorder(hex(0x2E86C8, 0.85), lineWidth: 3))
                    }
                }
            }
        }
    }
}

MainActor.assumeIsolated {
    let fm = FileManager.default
    let set = URL(fileURLWithPath: "build/AppIcon.iconset")
    try? fm.removeItem(at: set)
    try! fm.createDirectory(at: set, withIntermediateDirectories: true)
    let renderer = ImageRenderer(content: Icon())
    renderer.scale = 1
    guard let big = renderer.cgImage else { fatalError("render failed") }
    for (name, px) in [("16x16", 16), ("16x16@2x", 32), ("32x32", 32), ("32x32@2x", 64), ("128x128", 128),
                       ("128x128@2x", 256), ("256x256", 256), ("256x256@2x", 512), ("512x512", 512), ("512x512@2x", 1024)] {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        NSImage(cgImage: big, size: NSSize(width: 1024, height: 1024)).draw(in: NSRect(x: 0, y: 0, width: px, height: px))
        NSGraphicsContext.restoreGraphicsState()
        try! rep.representation(using: .png, properties: [:])!.write(to: set.appendingPathComponent("icon_\(name).png"))
    }
    try! NSBitmapImageRep(cgImage: big).representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: "build/AppIcon-1024.png"))
    print("iconset written")
}
