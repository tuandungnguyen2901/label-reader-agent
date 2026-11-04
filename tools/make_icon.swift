// Draws the Label Reader app icon: a white ingredient label with text lines and a magnifier,
// on a deep green background. 1024x1024 PNG, opaque (no alpha channel), no text.
//
// Usage (from the repo root):
//   swift tools/make_icon.swift App/Assets.xcassets/AppIcon.appiconset/AppIcon.png
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

let size = 1024
let outPath = CommandLine.arguments.count > 1
    ? CommandLine.arguments[1]
    : "App/Assets.xcassets/AppIcon.appiconset/AppIcon.png"

func rgb(_ r: CGFloat, _ g: CGFloat, _ b: CGFloat) -> CGColor {
    CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
}

let green = rgb(0.075, 0.322, 0.157)      // background, darker than the accent for contrast
let white = rgb(1, 1, 1)
let ink = rgb(0.075, 0.322, 0.157)        // text lines on the label
let yellow = rgb(1.0, 0.784, 0.180)       // magnifier ring + handle

guard let ctx = CGContext(
    data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
    space: CGColorSpace(name: CGColorSpace.sRGB)!,
    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue
) else { fatalError("No context") }

// CoreGraphics' origin is bottom-left; flip so the drawing code reads top-down.
ctx.translateBy(x: 0, y: CGFloat(size))
ctx.scaleBy(x: 1, y: -1)

// Background (full bleed; iOS applies the rounded mask).
ctx.setFillColor(green)
ctx.fill(CGRect(x: 0, y: 0, width: size, height: size))

// Label card, slightly tilted.
ctx.saveGState()
ctx.translateBy(x: 470, y: 470)
ctx.rotate(by: -0.10)
let card = CGRect(x: -270, y: -330, width: 540, height: 660)
ctx.addPath(CGPath(roundedRect: card, cornerWidth: 56, cornerHeight: 56, transform: nil))
ctx.setFillColor(white)
ctx.fillPath()

// "Text" lines: a bold title bar, then thinner ingredient lines.
ctx.setFillColor(ink)
let lines: [(y: CGFloat, width: CGFloat, height: CGFloat)] = [
    (-250, 300, 56),
    (-140, 420, 30),
    (-80, 380, 30),
    (-20, 420, 30),
    (40, 300, 30),
    (100, 360, 30),
]
for line in lines {
    let rect = CGRect(x: -210, y: line.y, width: line.width, height: line.height)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: line.height / 2, cornerHeight: line.height / 2, transform: nil))
}
ctx.fillPath()
ctx.restoreGState()

// Magnifier over the lower right of the label.
let center = CGPoint(x: 640, y: 640)
let radius: CGFloat = 170
let ring: CGFloat = 54

// Handle first, so the ring covers its end.
ctx.setStrokeColor(yellow)
ctx.setLineCap(.round)
ctx.setLineWidth(96)
ctx.move(to: CGPoint(x: center.x + radius * 0.72, y: center.y + radius * 0.72))
ctx.addLine(to: CGPoint(x: 900, y: 900))
ctx.strokePath()

// Lens: tinted glass over the label, then a dark outline and the bright ring.
ctx.setFillColor(rgb(0.86, 0.94, 0.88))
ctx.fillEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
ctx.setStrokeColor(green)
ctx.setLineWidth(ring + 24)
ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
ctx.setStrokeColor(yellow)
ctx.setLineWidth(ring)
ctx.strokeEllipse(in: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))

// Two magnified lines inside the lens, tilted like the label.
ctx.saveGState()
ctx.translateBy(x: center.x, y: center.y)
ctx.rotate(by: -0.10)
ctx.setFillColor(ink)
for (y, width) in [(-62.0, 200.0), (18.0, 140.0)] as [(CGFloat, CGFloat)] {
    let rect = CGRect(x: -100, y: y, width: width, height: 44)
    ctx.addPath(CGPath(roundedRect: rect, cornerWidth: 22, cornerHeight: 22, transform: nil))
}
ctx.fillPath()
ctx.restoreGState()

guard let image = ctx.makeImage(),
      let dest = CGImageDestinationCreateWithURL(URL(fileURLWithPath: outPath) as CFURL, UTType.png.identifier as CFString, 1, nil)
else { fatalError("Couldn't create image") }
CGImageDestinationAddImage(dest, image, nil)
guard CGImageDestinationFinalize(dest) else { fatalError("Couldn't write \(outPath)") }
print("Wrote \(outPath) (\(size)x\(size), opaque)")
