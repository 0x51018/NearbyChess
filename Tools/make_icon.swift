// Renders the 1024x1024 app icon (opaque RGB, no alpha) on the Mac:
//   swift Tools/make_icon.swift Resources/Assets.xcassets/AppIcon.appiconset/icon-1024.png
import AppKit

let size = 1024
let output = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"

let ctx = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: 0,
                    space: CGColorSpaceCreateDeviceRGB(),
                    bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let s = CGFloat(size)

// Background: board-style checker in two greens with a soft vertical gradient on top.
let light = CGColor(red: 0.33, green: 0.52, blue: 0.42, alpha: 1)
let dark = CGColor(red: 0.20, green: 0.38, blue: 0.30, alpha: 1)
let cell = s / 4
for row in 0..<4 {
    for col in 0..<4 {
        ctx.setFillColor((row + col) % 2 == 0 ? light : dark)
        ctx.fill(CGRect(x: CGFloat(col) * cell, y: CGFloat(row) * cell, width: cell, height: cell))
    }
}
let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(),
                          colors: [CGColor(red: 0, green: 0, blue: 0, alpha: 0.35),
                                   CGColor(red: 0, green: 0, blue: 0, alpha: 0.0)] as CFArray,
                          locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 0, y: 0), end: CGPoint(x: 0, y: s), options: [])

// Signal arcs (nearby connection), upper right.
ctx.setStrokeColor(CGColor(red: 0.98, green: 0.86, blue: 0.40, alpha: 1))
ctx.setLineCap(.round)
ctx.setLineWidth(34)
let center = CGPoint(x: s * 0.70, y: s * 0.70)
for (i, radius) in [s * 0.10, s * 0.17, s * 0.24].enumerated() {
    ctx.setAlpha(1.0 - CGFloat(i) * 0.22)
    ctx.addArc(center: center, radius: radius, startAngle: .pi * 0.08, endAngle: .pi * 0.42, clockwise: false)
    ctx.strokePath()
}
ctx.setAlpha(1)

// Knight glyph: white fill with a dark outline glyph on top.
let nsContext = NSGraphicsContext(cgContext: ctx, flipped: false)
NSGraphicsContext.current = nsContext
let font = NSFont.systemFont(ofSize: s * 0.62)
func draw(_ glyph: String, color: NSColor) {
    let text = NSAttributedString(string: glyph + "\u{FE0E}", attributes: [.font: font, .foregroundColor: color])
    let bounds = text.size()
    text.draw(at: CGPoint(x: (s - bounds.width) / 2 - s * 0.06, y: (s - bounds.height) / 2 - s * 0.05))
}
let shadow = NSShadow()
shadow.shadowColor = NSColor.black.withAlphaComponent(0.35)
shadow.shadowBlurRadius = 24
shadow.shadowOffset = NSSize(width: 0, height: -12)
shadow.set()
draw("♞", color: .white)
NSShadow().set()
draw("♘", color: NSColor(white: 0.08, alpha: 1))

let image = ctx.makeImage()!
let rep = NSBitmapImageRep(cgImage: image)
let data = rep.representation(using: .png, properties: [:])!
try! data.write(to: URL(fileURLWithPath: output))
print("ICON_WRITTEN \(output)")
