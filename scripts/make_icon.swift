import Foundation
import CoreGraphics
import ImageIO
import CoreText
import UniformTypeIdentifiers

let outPath = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.png"
let size = 1024
let W = CGFloat(size)
let H = CGFloat(size)

guard let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                          space: CGColorSpaceCreateDeviceRGB(),
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
    fatalError("cannot create bitmap context")
}

func color(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat, _ a: CGFloat = 1) -> CGColor {
    guard let c = CGColor(colorSpace: CGColorSpaceCreateDeviceRGB(), components: [r, g, b, a]) else {
        fatalError("invalid color")
    }
    return c
}

// Background: deep warm brown to ember
let bgColors = [color(0.07, 0.05, 0.05), color(0.16, 0.08, 0.07), color(0.30, 0.10, 0.09)] as CFArray
if let bgGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: bgColors, locations: [0, 0.55, 1]) {
    ctx.drawLinearGradient(bgGrad,
                           start: CGPoint(x: 0, y: H),
                           end: CGPoint(x: W, y: 0),
                           options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}

func radialGlow(center: CGPoint, radius: CGFloat, r: CGFloat, g: CGFloat, b: CGFloat, alpha: CGFloat) {
    let colors = [color(r, g, b, alpha), color(r, g, b, 0)] as CFArray
    if let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 1]) {
        ctx.drawRadialGradient(grad,
                               startCenter: center, startRadius: 0,
                               endCenter: center, endRadius: radius,
                               options: [])
    }
}

radialGlow(center: CGPoint(x: 240, y: 860), radius: 540, r: 1.0, g: 0.55, b: 0.30, alpha: 0.46)
radialGlow(center: CGPoint(x: 840, y: 170), radius: 540, r: 1.0, g: 0.30, b: 0.55, alpha: 0.40)

let cx = W / 2

// Soft vinyl ring behind the glyph
ctx.setStrokeColor(color(1.0, 0.86, 0.72, 0.16))
ctx.setLineWidth(4)
ctx.strokeEllipse(in: CGRect(x: cx - 332, y: H * 0.60 - 332, width: 664, height: 664))

// Glyph 觅
let font = CTFontCreateWithName("PingFangSC-Semibold" as CFString, 430, nil)
let textColor = color(1.0, 0.95, 0.90, 1)
let attrs: [NSAttributedString.Key: Any] = [
    NSAttributedString.Key(kCTFontAttributeName as String): font,
    NSAttributedString.Key(kCTForegroundColorAttributeName as String): textColor
]
let attrString = NSAttributedString(string: "觅", attributes: attrs)
let line = CTLineCreateWithAttributedString(attrString)
let glyphBounds = CTLineGetBoundsWithOptions(line, [.useGlyphPathBounds])
let glyphCenterY = H * 0.60
ctx.textPosition = CGPoint(x: cx - glyphBounds.midX, y: glyphCenterY - glyphBounds.midY)
CTLineDraw(line, ctx)

// Warm amber -> coral waveform under the glyph
let heights: [CGFloat] = [34, 62, 96, 128, 152, 120, 88, 60, 36]
let barWidth: CGFloat = 34
let gap: CGFloat = 27
let barCount = CGFloat(heights.count)
let totalW = barCount * barWidth + (barCount - 1) * gap
var x = (W - totalW) / 2
let baselineY = H * 0.165
for h in heights {
    let rect = CGRect(x: x, y: baselineY, width: barWidth, height: h)
    let path = CGPath(roundedRect: rect, cornerWidth: barWidth / 2, cornerHeight: barWidth / 2, transform: nil)
    ctx.saveGState()
    ctx.addPath(path)
    ctx.clip()
    let barColors = [color(1.0, 0.70, 0.42), color(1.0, 0.40, 0.60)] as CFArray
    if let barGrad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: barColors, locations: [0, 1]) {
        ctx.drawLinearGradient(barGrad,
                               start: CGPoint(x: x, y: baselineY),
                               end: CGPoint(x: x, y: baselineY + h),
                               options: [])
    }
    ctx.restoreGState()
    x += barWidth + gap
}

guard let image = ctx.makeImage() else {
    fatalError("cannot make image")
}
let url = URL(fileURLWithPath: outPath)
guard let dest = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
    fatalError("cannot create image destination")
}
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else {
    fatalError("cannot finalize png")
}
print("icon written: \(outPath)")
