#!/usr/bin/env swift

import AppKit
import Foundation

guard CommandLine.arguments.count == 2 else {
    fputs("Usage: generate-icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let specs: [(filename: String, pixels: Int)] = [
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

func renderIcon(pixels: Int) -> Data? {
    guard let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixels,
        pixelsHigh: pixels,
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

    rep.size = NSSize(width: pixels, height: pixels)

    guard let context = NSGraphicsContext(bitmapImageRep: rep) else {
        return nil
    }

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = context

    let s = CGFloat(pixels)
    let cg = context.cgContext
    cg.setAllowsAntialiasing(true)
    cg.setShouldAntialias(true)

    // macOS rounded icon plate with subtle inset
    let inset = s * 0.08
    let plateRect = CGRect(x: inset, y: inset, width: s - inset * 2, height: s - inset * 2)
    let cornerRadius = plateRect.width * 0.225
    let platePath = NSBezierPath(roundedRect: plateRect, xRadius: cornerRadius, yRadius: cornerRadius)

    cg.saveGState()
    platePath.addClip()

    let gradientColors = [
        NSColor(calibratedRed: 0.12, green: 0.16, blue: 0.29, alpha: 1.0).cgColor,
        NSColor(calibratedRed: 0.06, green: 0.09, blue: 0.18, alpha: 1.0).cgColor,
    ] as CFArray
    if let gradient = CGGradient(
        colorsSpace: CGColorSpaceCreateDeviceRGB(),
        colors: gradientColors,
        locations: [0.0, 1.0]
    ) {
        cg.drawLinearGradient(
            gradient,
            start: CGPoint(x: s * 0.5, y: s - inset),
            end: CGPoint(x: s * 0.5, y: inset),
            options: []
        )
    }
    cg.restoreGState()

    // Subtle border highlight
    NSColor.white.withAlphaComponent(0.14).setStroke()
    platePath.lineWidth = max(1.0, s * 0.012)
    platePath.stroke()

    // Laptop screen silhouette
    let screenWidth = s * 0.52
    let screenHeight = s * 0.34
    let screenX = (s - screenWidth) * 0.5
    let screenY = s * 0.35
    let screenRect = CGRect(x: screenX, y: screenY, width: screenWidth, height: screenHeight)
    let screenPath = NSBezierPath(roundedRect: screenRect, xRadius: s * 0.04, yRadius: s * 0.04)

    NSColor.white.withAlphaComponent(0.14).setFill()
    screenPath.fill()

    NSColor.white.withAlphaComponent(0.92).setStroke()
    screenPath.lineWidth = max(1.2, s * 0.036)
    screenPath.stroke()

    // Laptop base bar
    let baseWidth = s * 0.64
    let baseHeight = max(2.0, s * 0.05)
    let baseRect = CGRect(
        x: (s - baseWidth) * 0.5,
        y: screenY - baseHeight - s * 0.035,
        width: baseWidth,
        height: baseHeight
    )
    let basePath = NSBezierPath(roundedRect: baseRect, xRadius: baseHeight * 0.5, yRadius: baseHeight * 0.5)
    NSColor.white.withAlphaComponent(0.92).setFill()
    basePath.fill()

    // Warm awake glow dot inside screen (representing SleepDisabled = 1 / awake)
    let glowRadius = s * 0.085
    let glowCenter = CGPoint(x: s * 0.5, y: screenY + screenHeight * 0.5)
    let glowRect = CGRect(
        x: glowCenter.x - glowRadius,
        y: glowCenter.y - glowRadius,
        width: glowRadius * 2,
        height: glowRadius * 2
    )
    NSColor(calibratedRed: 1.0, green: 0.64, blue: 0.16, alpha: 1.0).setFill()
    NSBezierPath(ovalIn: glowRect).fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    guard let data = renderIcon(pixels: spec.pixels) else {
        fputs("Failed to render \(spec.filename)\n", stderr)
        exit(1)
    }
    try data.write(to: outputDir.appendingPathComponent(spec.filename))
}
