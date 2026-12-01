#!/usr/bin/env swift
import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

func renderIcon(size: Int) -> Data? {
    let s = CGFloat(size)
    guard let rep = NSBitmapImageRep(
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
    ) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    guard let ctx = NSGraphicsContext(bitmapImageRep: rep) else { return nil }
    NSGraphicsContext.current = ctx
    let cg = ctx.cgContext

    // macOS app icon outer inset (~10% padding)
    let inset = s * 0.095
    let cardRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = cardRect.width * 0.225
    let cardPath = NSBezierPath(roundedRect: cardRect, xRadius: cornerRadius, yRadius: cornerRadius)

    // Subtle charcoal gradient background
    let bgGradient = NSGradient(
        starting: NSColor(calibratedRed: 0.14, green: 0.16, blue: 0.20, alpha: 1.0),
        ending: NSColor(calibratedRed: 0.22, green: 0.25, blue: 0.30, alpha: 1.0)
    )
    bgGradient?.draw(in: cardPath, angle: 90)

    // Crisp subtle inner border
    NSColor.white.withAlphaComponent(0.14).setStroke()
    cardPath.lineWidth = max(1.0, s * 0.008)
    cardPath.stroke()

    // Stylized menu bar pill inside the icon
    let barWidth = cardRect.width * 0.78
    let barHeight = cardRect.height * 0.24
    let barRect = CGRect(
        x: (s - barWidth) / 2.0,
        y: (s - barHeight) / 2.0,
        width: barWidth,
        height: barHeight
    )
    let barPath = NSBezierPath(roundedRect: barRect, xRadius: barHeight * 0.32, yRadius: barHeight * 0.32)
    NSColor.white.withAlphaComponent(0.12).setFill()
    barPath.fill()
    NSColor.white.withAlphaComponent(0.22).setStroke()
    barPath.lineWidth = max(1.0, s * 0.006)
    barPath.stroke()

    // Hidden icons (muted dots on the left)
    let dotRadius = barHeight * 0.17
    let centerY = barRect.midY
    let leftStartX = barRect.minX + barWidth * 0.14
    let dotSpacing = barWidth * 0.12
    for i in 0..<3 {
        let cx = leftStartX + CGFloat(i) * dotSpacing
        let dotRect = CGRect(x: cx - dotRadius, y: centerY - dotRadius, width: dotRadius * 2, height: dotRadius * 2)
        NSColor.white.withAlphaComponent(0.38).setFill()
        NSBezierPath(ovalIn: dotRect).fill()
    }

    // Vertical divider
    let dividerX = barRect.minX + barWidth * 0.54
    let dividerW = max(1.5, s * 0.018)
    let dividerH = barHeight * 0.56
    let dividerRect = CGRect(x: dividerX - dividerW / 2.0, y: centerY - dividerH / 2.0, width: dividerW, height: dividerH)
    NSColor(calibratedRed: 0.42, green: 0.78, blue: 1.0, alpha: 0.95).setFill()
    NSBezierPath(roundedRect: dividerRect, xRadius: dividerW / 2.0, yRadius: dividerW / 2.0).fill()

    // Crisp chevron arrow on the right
    let chevronCenterX = barRect.minX + barWidth * 0.77
    let chevronHalfH = barHeight * 0.22
    let chevronW = barHeight * 0.22
    cg.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
    cg.setLineWidth(max(1.8, s * 0.028))
    cg.setLineCap(.round)
    cg.setLineJoin(.round)
    cg.beginPath()
    cg.move(to: CGPoint(x: chevronCenterX + chevronW * 0.4, y: centerY + chevronHalfH))
    cg.addLine(to: CGPoint(x: chevronCenterX - chevronW * 0.5, y: centerY))
    cg.addLine(to: CGPoint(x: chevronCenterX + chevronW * 0.4, y: centerY - chevronHalfH))
    cg.strokePath()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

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
    ("icon_512x512@2x.png", 1024)
]

for (filename, px) in specs {
    guard let data = renderIcon(size: px) else {
        fputs("Failed to render \(filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(filename))
}
