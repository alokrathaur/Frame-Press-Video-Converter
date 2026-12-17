import AppKit
import CoreGraphics
import Foundation

func renderIcon(size: Int) -> NSBitmapImageRep {
    let s = CGFloat(size)
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: size,
        pixelsHigh: size,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: s, height: s)

    NSGraphicsContext.saveGraphicsState()
    let ctx = NSGraphicsContext(bitmapImageRep: rep)!
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS Big Sur / Sonoma / Sequoia icon grid padding (~9.7% inset on 1024px)
    let pad = s * 0.097
    let iconRect = CGRect(x: pad, y: pad, width: s - 2 * pad, height: s - 2 * pad)
    let cornerRadius = iconRect.width * 0.2237

    let squirclePath = CGPath(
        roundedRect: iconRect,
        cornerWidth: cornerRadius,
        cornerHeight: cornerRadius,
        transform: nil
    )

    // Soft drop shadow beneath squircle
    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.018), blur: s * 0.035, color: NSColor.black.withAlphaComponent(0.45).cgColor)
    cg.addPath(squirclePath)
    cg.setFillColor(NSColor(calibratedRed: 0.07, green: 0.09, blue: 0.14, alpha: 1.0).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Clip to squircle for background gradient & ambient glow
    cg.saveGState()
    cg.addPath(squirclePath)
    cg.clip()

    let cs = CGColorSpaceCreateDeviceRGB()
    let bgColors = [
        NSColor(calibratedRed: 0.11, green: 0.14, blue: 0.22, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.06, green: 0.08, blue: 0.13, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.04, green: 0.05, blue: 0.09, alpha: 1.0).cgColor
    ] as CFArray
    let bgGrad = CGGradient(colorsSpace: cs, colors: bgColors, locations: [0.0, 0.55, 1.0])!
    cg.drawLinearGradient(
        bgGrad,
        start: CGPoint(x: iconRect.midX, y: iconRect.maxY),
        end: CGPoint(x: iconRect.midX, y: iconRect.minY),
        options: []
    )

    // Subtle radial cyan-indigo glow in center
    let glowColors = [
        NSColor(calibratedRed: 0.18, green: 0.62, blue: 0.98, alpha: 0.28).cgColor,
        NSColor(calibratedRed: 0.35, green: 0.34, blue: 0.92, alpha: 0.10).cgColor,
        NSColor.clear.cgColor
    ] as CFArray
    let glowGrad = CGGradient(colorsSpace: cs, colors: glowColors, locations: [0.0, 0.45, 1.0])!
    cg.drawRadialGradient(
        glowGrad,
        startCenter: CGPoint(x: iconRect.midX, y: iconRect.midY + iconRect.height * 0.06),
        startRadius: 0,
        endCenter: CGPoint(x: iconRect.midX, y: iconRect.midY),
        endRadius: iconRect.width * 0.56,
        options: []
    )

    // Subtle top rim reflection
    let rimPath = CGPath(
        roundedRect: iconRect.insetBy(dx: s * 0.004, dy: s * 0.004),
        cornerWidth: cornerRadius - s * 0.004,
        cornerHeight: cornerRadius - s * 0.004,
        transform: nil
    )
    cg.addPath(rimPath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.18).cgColor)
    cg.setLineWidth(max(1.0, s * 0.008))
    cg.strokePath()

    // Outer dashed / subtle reference frame (original un-compressed frame)
    let outerFrameW = iconRect.width * 0.68
    let outerFrameH = iconRect.height * 0.48
    let outerFrame = CGRect(
        x: iconRect.midX - outerFrameW / 2,
        y: iconRect.midY - outerFrameH / 2,
        width: outerFrameW,
        height: outerFrameH
    )
    let outerFramePath = CGPath(
        roundedRect: outerFrame,
        cornerWidth: s * 0.036,
        cornerHeight: s * 0.036,
        transform: nil
    )
    cg.addPath(outerFramePath)
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.16).cgColor)
    cg.setLineWidth(max(1.0, s * 0.012))
    cg.strokePath()

    // Inner precision compressed frame
    let innerFrameW = iconRect.width * 0.44
    let innerFrameH = iconRect.height * 0.34
    let innerFrame = CGRect(
        x: iconRect.midX - innerFrameW / 2,
        y: iconRect.midY - innerFrameH / 2,
        width: innerFrameW,
        height: innerFrameH
    )
    let innerRadius = s * 0.034
    let innerFramePath = CGPath(
        roundedRect: innerFrame,
        cornerWidth: innerRadius,
        cornerHeight: innerRadius,
        transform: nil
    )

    // Fill inner frame with glossy translucent glass + play/aperture emblem
    cg.saveGState()
    cg.addPath(innerFramePath)
    cg.clip()
    let cardColors = [
        NSColor(calibratedRed: 0.20, green: 0.72, blue: 0.99, alpha: 0.32).cgColor,
        NSColor(calibratedRed: 0.36, green: 0.40, blue: 0.96, alpha: 0.24).cgColor
    ] as CFArray
    let cardGrad = CGGradient(colorsSpace: cs, colors: cardColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        cardGrad,
        start: CGPoint(x: innerFrame.minX, y: innerFrame.maxY),
        end: CGPoint(x: innerFrame.maxX, y: innerFrame.minY),
        options: []
    )
    cg.restoreGState()

    // Inner frame bright border gradient
    cg.saveGState()
    cg.addPath(innerFramePath)
    cg.setLineWidth(max(1.2, s * 0.022))
    cg.replacePathWithStrokedPath()
    cg.clip()
    let borderColors = [
        NSColor(calibratedRed: 0.45, green: 0.88, blue: 1.0, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.48, green: 0.52, blue: 1.0, alpha: 1.0).cgColor
    ] as CFArray
    let borderGrad = CGGradient(colorsSpace: cs, colors: borderColors, locations: [0.0, 1.0])!
    cg.drawLinearGradient(
        borderGrad,
        start: CGPoint(x: innerFrame.minX, y: innerFrame.maxY),
        end: CGPoint(x: innerFrame.maxX, y: innerFrame.minY),
        options: []
    )
    cg.restoreGState()

    // Crisp centered Play triangle inside the inner frame
    let triSize = s * 0.115
    let triCenterX = innerFrame.midX + triSize * 0.08
    let triCenterY = innerFrame.midY
    let triPath = CGMutablePath()
    triPath.move(to: CGPoint(x: triCenterX - triSize * 0.48, y: triCenterY + triSize * 0.55))
    triPath.addLine(to: CGPoint(x: triCenterX + triSize * 0.58, y: triCenterY))
    triPath.addLine(to: CGPoint(x: triCenterX - triSize * 0.48, y: triCenterY - triSize * 0.55))
    triPath.closeSubpath()

    cg.saveGState()
    cg.setShadow(offset: CGSize(width: 0, height: -s * 0.008), blur: s * 0.02, color: NSColor(calibratedRed: 0.15, green: 0.65, blue: 1.0, alpha: 0.5).cgColor)
    cg.addPath(triPath)
    cg.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    cg.fillPath()
    cg.restoreGState()

    // Left & Right inward compression chevrons (pressing the frame cleanly)
    func drawChevron(pointingRight: Bool, tipX: CGFloat, centerY: CGFloat) {
        let dir: CGFloat = pointingRight ? 1 : -1
        let wingX = s * 0.055
        let wingY = s * 0.068
        let chevron = CGMutablePath()
        chevron.move(to: CGPoint(x: tipX - dir * wingX, y: centerY + wingY))
        chevron.addLine(to: CGPoint(x: tipX, y: centerY))
        chevron.addLine(to: CGPoint(x: tipX - dir * wingX, y: centerY - wingY))

        cg.saveGState()
        cg.setLineCap(.round)
        cg.setLineJoin(.round)
        cg.setLineWidth(max(1.5, s * 0.026))
        cg.setShadow(offset: .zero, blur: s * 0.02, color: NSColor(calibratedRed: 0.25, green: 0.82, blue: 1.0, alpha: 0.55).cgColor)
        cg.setStrokeColor(NSColor(calibratedRed: 0.42, green: 0.87, blue: 1.0, alpha: 1.0).cgColor)
        cg.addPath(chevron)
        cg.strokePath()
        cg.restoreGState()
    }

    drawChevron(pointingRight: true, tipX: innerFrame.minX - s * 0.045, centerY: iconRect.midY)
    drawChevron(pointingRight: false, tipX: innerFrame.maxX + s * 0.045, centerY: iconRect.midY)

    cg.restoreGState()
    NSGraphicsContext.restoreGraphicsState()
    return rep
}

let args = CommandLine.arguments
guard args.count >= 3 else {
    fputs("Usage: swift generate_icon.swift <iconset_dir> <xcassets_appiconset_dir>\n", stderr)
    exit(1)
}

let iconsetDir = URL(fileURLWithPath: args[1])
let xcassetsDir = URL(fileURLWithPath: args[2])
try FileManager.default.createDirectory(at: iconsetDir, withIntermediateDirectories: true)
try FileManager.default.createDirectory(at: xcassetsDir, withIntermediateDirectories: true)

let specs: [(String, Int)] = [
    ("icon_16x16.png", 16),
    ("icon_16x16@2x.png", 32),
    ("icon_32x32.png", 32),
    ("icon_32x32@2x.png", 64),
    ("icon_128x128.png", 128),
    ("icon_128x128@2x.png", 256),
    ("icon_256x256.png", 256),
    ("icon_256x256@2x.png", 512),
    ("icon_512x512.png", 512),
    ("icon_512x512@2x.png", 1024),
]

for (filename, px) in specs {
    let rep = renderIcon(size: px)
    let data = rep.representation(using: .png, properties: [:])!
    try data.write(to: iconsetDir.appendingPathComponent(filename))
    try data.write(to: xcassetsDir.appendingPathComponent(filename))
}

let contentsJSON = """
{
  "images" : [
    { "filename" : "icon_16x16.png", "idiom" : "mac", "scale" : "1x", "size" : "16x16" },
    { "filename" : "icon_16x16@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "16x16" },
    { "filename" : "icon_32x32.png", "idiom" : "mac", "scale" : "1x", "size" : "32x32" },
    { "filename" : "icon_32x32@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "32x32" },
    { "filename" : "icon_128x128.png", "idiom" : "mac", "scale" : "1x", "size" : "128x128" },
    { "filename" : "icon_128x128@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "128x128" },
    { "filename" : "icon_256x256.png", "idiom" : "mac", "scale" : "1x", "size" : "256x256" },
    { "filename" : "icon_256x256@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "256x256" },
    { "filename" : "icon_512x512.png", "idiom" : "mac", "scale" : "1x", "size" : "512x512" },
    { "filename" : "icon_512x512@2x.png", "idiom" : "mac", "scale" : "2x", "size" : "512x512" }
  ],
  "info" : {
    "author" : "xcode",
    "version" : 1
  }
}
"""
try contentsJSON.write(to: xcassetsDir.appendingPathComponent("Contents.json"), atomically: true, encoding: .utf8)
print("Generated AppIcon assets successfully.")
