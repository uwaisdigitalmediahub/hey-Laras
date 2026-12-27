// Menggambar ikon Hey Laras (1024x1024) tanpa aset luar.
// Pakai: swift scripts/make-icon.swift build/icon-1024.png
import AppKit

let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon-1024.png"
let size: CGFloat = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(size), pixelsHigh: Int(size), bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let ctx = NSGraphicsContext.current!.cgContext

// Latar: kotak membulat ala macOS dengan gradasi ungu ke biru.
let inset: CGFloat = 100
let rect = CGRect(x: inset, y: inset, width: size - inset * 2, height: size - inset * 2)
let path = CGPath(roundedRect: rect, cornerWidth: 185, cornerHeight: 185, transform: nil)
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -14), blur: 30, color: NSColor.black.withAlphaComponent(0.35).cgColor)
ctx.addPath(path); ctx.setFillColor(NSColor.black.cgColor); ctx.fillPath()
ctx.restoreGState()
ctx.saveGState()
ctx.addPath(path); ctx.clip()
let colors = [NSColor(calibratedRed: 0.42, green: 0.20, blue: 0.86, alpha: 1).cgColor,
              NSColor(calibratedRed: 0.16, green: 0.45, blue: 0.98, alpha: 1).cgColor,
              NSColor(calibratedRed: 0.10, green: 0.78, blue: 0.86, alpha: 1).cgColor] as CFArray
let grad = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors, locations: [0, 0.6, 1])!
ctx.drawLinearGradient(grad, start: CGPoint(x: rect.minX, y: rect.maxY), end: CGPoint(x: rect.maxX, y: rect.minY), options: [])
// Kilau halus
let glow = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: [NSColor.white.withAlphaComponent(0.28).cgColor, NSColor.white.withAlphaComponent(0).cgColor] as CFArray, locations: [0, 1])!
ctx.drawRadialGradient(glow, startCenter: CGPoint(x: size * 0.32, y: size * 0.78), startRadius: 0, endCenter: CGPoint(x: size * 0.32, y: size * 0.78), endRadius: 520, options: [])

// Gelombang suara
let heights: [CGFloat] = [0.18, 0.34, 0.56, 0.78, 0.56, 0.38, 0.62, 0.40, 0.22]
let barW: CGFloat = 46, gap: CGFloat = 30
let total = CGFloat(heights.count) * barW + CGFloat(heights.count - 1) * gap
var x = (size - total) / 2
let midY = size * 0.47
ctx.setFillColor(NSColor.white.cgColor)
for h in heights {
    let bh = h * 470
    let bar = CGPath(roundedRect: CGRect(x: x, y: midY - bh / 2, width: barW, height: bh), cornerWidth: barW / 2, cornerHeight: barW / 2, transform: nil)
    ctx.addPath(bar); ctx.fillPath()
    x += barW + gap
}
// Bintang kecil (asisten)
func sparkle(_ c: CGPoint, _ r: CGFloat) {
    let p = CGMutablePath()
    p.move(to: CGPoint(x: c.x, y: c.y + r))
    p.addQuadCurve(to: CGPoint(x: c.x + r, y: c.y), control: c)
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y - r), control: c)
    p.addQuadCurve(to: CGPoint(x: c.x - r, y: c.y), control: c)
    p.addQuadCurve(to: CGPoint(x: c.x, y: c.y + r), control: c)
    ctx.addPath(p); ctx.fillPath()
}
ctx.setFillColor(NSColor.white.withAlphaComponent(0.95).cgColor)
sparkle(CGPoint(x: size * 0.74, y: size * 0.75), 62)
sparkle(CGPoint(x: size * 0.82, y: size * 0.64), 28)
ctx.restoreGState()
NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
print("ikon: \(out)")
