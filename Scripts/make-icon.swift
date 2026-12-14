// Draws the app icon: a 5-blade fan on a cool gradient squircle with a warm heat arc.
// Usage: swift Scripts/make-icon.swift <output.png> (1024×1024)
import AppKit

let size: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext
let space = CGColorSpaceCreateDeviceRGB()

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(red: CGFloat(hex >> 16 & 0xFF) / 255, green: CGFloat(hex >> 8 & 0xFF) / 255, blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

// Background squircle (macOS icon grid: 824 pt body centred in 1024).
let inset: CGFloat = 100
let body = CGRect(x: inset, y: inset, width: size - 2 * inset, height: size - 2 * inset)
let bg = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: color(0x000000, 0.35))
ctx.addPath(bg); ctx.setFillColor(color(0x0B1E3A)); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(bg); ctx.clip()
let bgGradient = CGGradient(colorsSpace: space, colors: [color(0x0E2A55), color(0x0A6E8C), color(0x18B5B0)] as CFArray, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(bgGradient, start: CGPoint(x: body.minX, y: body.minY), end: CGPoint(x: body.maxX, y: body.maxY), options: [])

let center = CGPoint(x: size / 2, y: size / 2 + 20)

// Heat arc: orange → red, lower part of the ring, hints at temperature control.
ctx.setLineWidth(34)
ctx.setLineCap(.round)
let arc = CGMutablePath()
arc.addArc(center: center, radius: 318, startAngle: .pi * 1.15, endAngle: .pi * 1.85, clockwise: false)
ctx.addPath(arc)
ctx.replacePathWithStrokedPath()
ctx.clip()
let heat = CGGradient(colorsSpace: space, colors: [color(0xFFB13B), color(0xFF4D3A)] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(heat, start: CGPoint(x: center.x - 318, y: 0), end: CGPoint(x: center.x + 318, y: 0), options: [])
ctx.restoreGState()

// Thin cool ring for the upper part.
ctx.saveGState()
ctx.addPath(bg); ctx.clip()
ctx.setStrokeColor(color(0xFFFFFF, 0.28))
ctx.setLineWidth(14)
ctx.setLineCap(.round)
ctx.addArc(center: center, radius: 318, startAngle: -.pi * 0.08, endAngle: .pi * 1.08, clockwise: false)
ctx.strokePath()

// Fan blades: swept scimitar shapes, narrow at the hub and wide at the tip.
func polar(_ r: CGFloat, _ deg: CGFloat) -> CGPoint {
    CGPoint(x: r * cos(deg * .pi / 180), y: r * sin(deg * .pi / 180))
}
ctx.setShadow(offset: CGSize(width: 0, height: -6), blur: 14, color: color(0x000000, 0.3))
let bladeCount = 7
for i in 0..<bladeCount {
    ctx.saveGState()
    ctx.translateBy(x: center.x, y: center.y)
    ctx.rotate(by: CGFloat(i) * 2 * .pi / CGFloat(bladeCount))
    let blade = CGMutablePath()
    blade.move(to: polar(62, -6))
    blade.addCurve(to: polar(268, 18), control1: polar(150, -14), control2: polar(235, -6))
    blade.addQuadCurve(to: polar(238, 46), control: polar(292, 36))
    blade.addCurve(to: polar(62, 26), control1: polar(185, 38), control2: polar(110, 34))
    blade.closeSubpath()
    ctx.addPath(blade)
    ctx.setFillColor(color(0xF4FBFF))
    ctx.fillPath()
    ctx.restoreGState()
}

// Hub.
ctx.setShadow(offset: .zero, blur: 0, color: nil)
ctx.setFillColor(color(0xF4FBFF))
ctx.fillEllipse(in: CGRect(x: center.x - 72, y: center.y - 72, width: 144, height: 144))
ctx.setFillColor(color(0x0A6E8C))
ctx.fillEllipse(in: CGRect(x: center.x - 34, y: center.y - 34, width: 68, height: 68))
ctx.restoreGState()

NSGraphicsContext.current = nil
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("wrote \(out)")
