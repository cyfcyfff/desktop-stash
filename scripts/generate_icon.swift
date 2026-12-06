import AppKit
import Foundation

guard CommandLine.arguments.count >= 2 else {
    fputs("Usage: swift generate_icon.swift <output-iconset-dir>\n", stderr)
    exit(1)
}

let outputDir = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)

let specs: [(name: String, px: Int)] = [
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

func renderIcon(pixelSize: Int) -> Data? {
    let rep = NSBitmapImageRep(
        bitmapDataPlanes: nil,
        pixelsWide: pixelSize,
        pixelsHigh: pixelSize,
        bitsPerSample: 8,
        samplesPerPixel: 4,
        hasAlpha: true,
        isPlanar: false,
        colorSpaceName: .deviceRGB,
        bytesPerRow: 0,
        bitsPerPixel: 0
    )!
    rep.size = NSSize(width: pixelSize, height: pixelSize)

    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

    let s = CGFloat(pixelSize)
    let padding = s * 0.08
    let bodyRect = NSRect(x: padding, y: padding, width: s - padding * 2, height: s - padding * 2)
    let cornerRadius = bodyRect.width * 0.225

    // 外层阴影
    let shadow = NSShadow()
    shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
    shadow.shadowOffset = NSSize(width: 0, height: -s * 0.02)
    shadow.shadowBlurRadius = s * 0.045
    shadow.set()

    let bgPath = NSBezierPath(roundedRect: bodyRect, xRadius: cornerRadius, yRadius: cornerRadius)
    let gradient = NSGradient(colors: [
        NSColor(calibratedRed: 0.14, green: 0.20, blue: 0.36, alpha: 1.0),
        NSColor(calibratedRed: 0.24, green: 0.42, blue: 0.72, alpha: 1.0),
        NSColor(calibratedRed: 0.32, green: 0.62, blue: 0.86, alpha: 1.0)
    ])!
    gradient.draw(in: bgPath, angle: 62)

    NSShadow().set()

    // 内部柔和边框高光
    NSColor.white.withAlphaComponent(0.28).setStroke()
    bgPath.lineWidth = max(1, s * 0.014)
    bgPath.stroke()

    // 后层两张迷你文件夹卡片装饰
    let backCardRect = NSRect(x: s * 0.27, y: s * 0.50, width: s * 0.46, height: s * 0.26)
    let backCardPath = NSBezierPath(roundedRect: backCardRect, xRadius: s * 0.045, yRadius: s * 0.045)
    NSColor(calibratedWhite: 1.0, alpha: 0.38).setFill()
    backCardPath.fill()

    let midCardRect = NSRect(x: s * 0.23, y: s * 0.43, width: s * 0.54, height: s * 0.27)
    let midCardPath = NSBezierPath(roundedRect: midCardRect, xRadius: s * 0.05, yRadius: s * 0.05)
    NSColor(calibratedWhite: 1.0, alpha: 0.66).setFill()
    midCardPath.fill()

    // 前层收纳盒托盘（带中央缺口）
    let trayRect = NSRect(x: s * 0.19, y: s * 0.21, width: s * 0.62, height: s * 0.31)
    let trayPath = NSBezierPath(roundedRect: trayRect, xRadius: s * 0.065, yRadius: s * 0.065)
    NSColor.white.withAlphaComponent(0.96).setFill()
    trayPath.fill()

    // 托盘前口凹槽指示
    let notchRect = NSRect(x: s * 0.39, y: s * 0.43, width: s * 0.22, height: s * 0.055)
    let notchPath = NSBezierPath(roundedRect: notchRect, xRadius: s * 0.028, yRadius: s * 0.028)
    NSColor(calibratedRed: 0.21, green: 0.37, blue: 0.64, alpha: 0.85).setFill()
    notchPath.fill()

    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])
}

for spec in specs {
    if let pngData = renderIcon(pixelSize: spec.px) {
        let dest = outputDir.appendingPathComponent(spec.name)
        try pngData.write(to: dest)
    }
}
print("Generated \(specs.count) icon assets at \(outputDir.path)")
