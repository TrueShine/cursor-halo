import CoreGraphics
import CoreText
import Foundation
import ImageIO
import UniformTypeIdentifiers

let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

func color(_ hex: UInt32, alpha: CGFloat = 1) -> CGColor {
    let red = CGFloat((hex >> 16) & 255) / 255
    let green = CGFloat((hex >> 8) & 255) / 255
    let blue = CGFloat(hex & 255) / 255
    return CGColor(srgbRed: red, green: green, blue: blue, alpha: alpha)
}

let navy = color(0x222F50)
let black = color(0x080B14)
let amber = color(0xFFC21A)

func drawBackground(_ context: CGContext, from: CGPoint, to: CGPoint) {
    let gradient = CGGradient(colorsSpace: colorSpace, colors: [navy, black] as CFArray, locations: nil)!
    context.drawLinearGradient(gradient, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

// Shared artwork for the icon and banner, in the AppIcon.svg coordinate space.
func drawCursor(_ context: CGContext) {
    func circle(radius: CGFloat) -> CGRect {
        CGRect(x: 422 - radius, y: 359 - radius, width: 2 * radius, height: 2 * radius)
    }

    for (radius, width, alpha): (CGFloat, CGFloat, CGFloat) in [(204, 8, 0.2), (163, 11, 0.4), (120, 27, 1)] {
        context.setStrokeColor(amber.copy(alpha: alpha)!)
        context.setLineWidth(width)
        context.strokeEllipse(in: circle(radius: radius))
    }
    context.setFillColor(amber.copy(alpha: 0.13)!)
    context.fillEllipse(in: circle(radius: 120 - 27 / 2))

    let arrow = CGMutablePath()
    arrow.addLines(between: [
        CGPoint(x: 422, y: 359), CGPoint(x: 462, y: 696), CGPoint(x: 533, y: 620),
        CGPoint(x: 595, y: 759), CGPoint(x: 664, y: 728), CGPoint(x: 600, y: 589),
        CGPoint(x: 708, y: 593),
    ])
    arrow.closeSubpath()
    context.setFillColor(color(0xFFFFFF))
    context.setStrokeColor(black)
    context.setLineWidth(22)
    context.setLineJoin(.round)
    context.addPath(arrow)
    context.drawPath(using: .fillStroke)
}

func drawIcon(_ context: CGContext) {
    let tile = CGMutablePath()
    tile.move(to: CGPoint(x: 512, y: 65))
    for (end, first, second) in [
        (CGPoint(x: 883, y: 141), CGPoint(x: 700, y: 65), CGPoint(x: 807, y: 65)),
        (CGPoint(x: 959, y: 512), CGPoint(x: 959, y: 217), CGPoint(x: 959, y: 324)),
        (CGPoint(x: 883, y: 883), CGPoint(x: 959, y: 700), CGPoint(x: 959, y: 807)),
        (CGPoint(x: 512, y: 959), CGPoint(x: 807, y: 959), CGPoint(x: 700, y: 959)),
        (CGPoint(x: 141, y: 883), CGPoint(x: 324, y: 959), CGPoint(x: 217, y: 959)),
        (CGPoint(x: 65, y: 512), CGPoint(x: 65, y: 807), CGPoint(x: 65, y: 700)),
        (CGPoint(x: 141, y: 141), CGPoint(x: 65, y: 324), CGPoint(x: 65, y: 217)),
        (CGPoint(x: 512, y: 65), CGPoint(x: 217, y: 65), CGPoint(x: 324, y: 65)),
    ] {
        tile.addCurve(to: end, control1: first, control2: second)
    }
    tile.closeSubpath()
    context.addPath(tile)
    context.clip()
    drawBackground(context, from: CGPoint(x: 64, y: 64), to: CGPoint(x: 960, y: 960))
    context.setStrokeColor(color(0x879BC8, alpha: 0.31))
    context.setLineWidth(8)
    context.addPath(tile)
    context.strokePath()
    drawCursor(context)
}

func drawText(_ text: String, font: String, size: CGFloat, fill: CGColor, at baseline: CGPoint,
              on context: CGContext) {
    let attributes: [NSAttributedString.Key: Any] = [
        NSAttributedString.Key(kCTFontAttributeName as String): CTFontCreateWithName(font as CFString, size, nil),
        NSAttributedString.Key(kCTForegroundColorAttributeName as String): fill,
    ]
    let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attributes))
    context.saveGState()
    context.translateBy(x: baseline.x, y: baseline.y)
    context.scaleBy(x: 1, y: -1)
    context.textMatrix = .identity
    context.textPosition = .zero
    CTLineDraw(line, context)
    context.restoreGState()
}

func drawBanner(_ context: CGContext) {
    drawBackground(context, from: .zero, to: CGPoint(x: 1060, y: 640))
    context.saveGState()
    context.translateBy(x: -47, y: -14)
    context.scaleBy(x: 0.76, y: 0.76)
    drawCursor(context)
    context.restoreGState()

    drawText("Cursor Halo", font: "AppleSDGothicNeo-Bold", size: 105, fill: color(0xFFFFFF),
             at: CGPoint(x: 520, y: 323), on: context)
    drawText("macOS 커서 하이라이트 · 클릭 물결 · 스포트라이트 · 트레일",
             font: "AppleSDGothicNeo-Medium", size: 28, fill: color(0xCDD6EA),
             at: CGPoint(x: 526, y: 379), on: context)
}

func writePNG(to url: URL, width: Int, height: Int, scale: CGFloat = 1,
              draw: (CGContext) -> Void) throws {
    guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                  bytesPerRow: 0, space: colorSpace,
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.coderInvalidValue)
    }
    context.translateBy(x: 0, y: CGFloat(height))
    context.scaleBy(x: scale, y: -scale)
    draw(context)

    guard let image = context.makeImage(),
          let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSURLErrorKey: url])
    }
}

func renderAssets() throws {
    let files = FileManager.default
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
    let iconDirectory = root.appendingPathComponent("assets/icon")
    let bannerDirectory = root.appendingPathComponent("assets/banner")
    let scratch = files.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    let iconset = scratch.appendingPathComponent("AppIcon.iconset")
    try files.createDirectory(at: iconset, withIntermediateDirectories: true)
    defer { try? files.removeItem(at: scratch) }
    try files.createDirectory(at: iconDirectory, withIntermediateDirectories: true)
    try files.createDirectory(at: bannerDirectory, withIntermediateDirectories: true)

    let master = iconDirectory.appendingPathComponent("AppIcon-1024.png")
    try writePNG(to: master, width: 1024, height: 1024, draw: drawIcon)
    for size in [16, 32, 128, 256, 512] {
        for density in [1, 2] {
            let pixels = size * density
            let suffix = density == 2 ? "@2x" : ""
            let target = iconset.appendingPathComponent("icon_\(size)x\(size)\(suffix).png")
            if pixels == 1024 {
                try files.copyItem(at: master, to: target)
            } else {
                try writePNG(to: target, width: pixels, height: pixels, scale: CGFloat(pixels) / 1024, draw: drawIcon)
            }
        }
    }

    let iconutil = Process()
    iconutil.executableURL = URL(fileURLWithPath: "/usr/bin/iconutil")
    iconutil.arguments = ["-c", "icns", iconset.path, "-o", iconDirectory.appendingPathComponent("AppIcon.icns").path]
    try iconutil.run()
    iconutil.waitUntilExit()
    guard iconutil.terminationStatus == 0 else {
        throw CocoaError(.fileWriteUnknown, userInfo: [NSLocalizedDescriptionKey: "iconutil exited with status \(iconutil.terminationStatus)"])
    }

    try writePNG(to: bannerDirectory.appendingPathComponent("cursor-halo-banner.png"),
                 width: 1280, height: 640, draw: drawBanner)
}

try renderAssets()
