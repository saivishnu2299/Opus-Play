// Draws Opus Play's icon, 1024 by 1024: swift icon.swift OUT.png
// What is kept is light, what is heard is dark, and the record lies across both.
import AppKit

let side = 1024.0
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
func rgb(_ x: Int, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(x >> 16 & 255) / 255, green: Double(x >> 8 & 255) / 255, blue: Double(x & 255) / 255, alpha: a) }
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: Int(side), height: Int(side), bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
func shade(_ from: Int, _ to: Int, _ r: CGRect) {
    let g = CGGradient(colorsSpace: space, colors: [rgb(from), rgb(to)] as CFArray, locations: [0, 1])!
    c.saveGState(); c.clip(to: r)
    c.drawLinearGradient(g, start: CGPoint(x: r.midX, y: r.maxY), end: CGPoint(x: r.midX, y: r.minY), options: [])
    c.restoreGState()
}

/// The shape macOS gives its icons: corners that begin to bend early (a superellipse's, as in Apple's template).
func plate(_ r: CGRect, _ k: Double) -> CGPath {
    let p = CGMutablePath(), m = k * 1.528665
    func at(_ x: Double, _ y: Double, _ corner: Int) -> CGPoint {
        switch corner { case 0: return CGPoint(x: r.maxX - x, y: r.maxY - y); case 1: return CGPoint(x: r.maxX - x, y: r.minY + y); case 2: return CGPoint(x: r.minX + x, y: r.minY + y); default: return CGPoint(x: r.minX + x, y: r.maxY - y) }
    }
    for i in 0..<4 {
        // Along the top to the right, and so round.
        func q(_ a: Double, _ b: Double) -> CGPoint { i % 2 == 0 ? at(a, b, i) : at(b, a, i) }
        if i == 0 { p.move(to: q(m, 0)) } else { p.addLine(to: q(m, 0)) }
        p.addCurve(to: q(k * 0.63149379, k * 0.07491139), control1: q(k * 1.08849296, 0), control2: q(k * 0.86840694, 0))
        p.addCurve(to: q(k * 0.07491139, k * 0.63149379), control1: q(k * 0.37282383, k * 0.16905956), control2: q(k * 0.16905956, k * 0.37282383))
        p.addCurve(to: q(0, m), control1: q(0, k * 0.86840694), control2: q(0, k * 1.08849296))
    }
    p.closeSubpath()
    return p
}

let r = CGRect(x: 100, y: 100, width: 824, height: 824)
let shape = plate(r, 185.4)
let mid = side / 2
let (paper, heard) = (0xf3f4f2, 0x2b0f10)

c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -12), blur: 28, color: rgb(0, 0.3))
c.addPath(shape); c.setFillColor(rgb(heard)); c.fillPath()
c.restoreGState()

c.saveGState()
c.addPath(shape); c.clip()
shade(0xfbfcfa, 0xe4e7e4, CGRect(x: r.minX, y: r.minY, width: mid - r.minX, height: r.height))
shade(0x45191a, 0x240b0c, CGRect(x: mid, y: r.minY, width: r.maxX - mid, height: r.height))

// The record is the O of Opus: dark where the ground is light, light where it is dark.
let far = 306.0, dot = 112.0, air = 22.0
for (from, ink, groove, ground) in [(r.minX, heard, 0x7a5a5a, 0xf0f2ef), (mid, paper, 0xa89d9a, 0x351213)] {
    c.saveGState(); c.clip(to: CGRect(x: from, y: r.minY, width: mid - r.minX, height: r.height))
    c.setFillColor(rgb(ink)); c.fillEllipse(in: CGRect(x: mid - far, y: mid - far, width: far * 2, height: far * 2))
    for (k, w, a) in [(176.0, 6.0, 0.6), (208.0, 6.0, 0.6), (238.0, 6.0, 0.6), (270.0, 6.0, 0.6)] {
        c.setLineWidth(w); c.setStrokeColor(rgb(groove, a)); c.strokeEllipse(in: CGRect(x: mid - k, y: mid - k, width: k * 2, height: k * 2))
    }
    c.setFillColor(rgb(ground)); c.fillEllipse(in: CGRect(x: mid - dot - air, y: mid - dot - air, width: (dot + air) * 2, height: (dot + air) * 2))
    c.restoreGState()
}
// In the middle the blue disc that plays, with the white mark that turns as the song goes on.
let disc = CGRect(x: mid - dot, y: mid - dot, width: dot * 2, height: dot * 2)
c.saveGState(); c.addEllipse(in: disc); c.clip(); shade(0x3d62f2, 0x2245cf, disc); c.restoreGState()
let turn = 1.02
c.setStrokeColor(rgb(0xffffff)); c.setLineWidth(19)
c.move(to: CGPoint(x: mid + cos(turn) * dot * 0.52, y: mid + sin(turn) * dot * 0.52)); c.addLine(to: CGPoint(x: mid + cos(turn) * dot * 0.86, y: mid + sin(turn) * dot * 0.86)); c.strokePath()

// A thin light along the upper edge, as on every plate.
c.addPath(shape); c.setLineWidth(5); c.replacePathWithStrokedPath(); c.clip()
c.drawLinearGradient(CGGradient(colorsSpace: space, colors: [rgb(0xffffff, 0.5), rgb(0xffffff, 0.04)] as CFArray, locations: [0, 1])!, start: CGPoint(x: mid, y: r.maxY), end: CGPoint(x: mid, y: mid), options: [])
c.restoreGState()

let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
