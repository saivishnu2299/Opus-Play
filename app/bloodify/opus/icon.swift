// Draws Opus Play's icon at one size: swift icon.swift OUT.png 1024
// Half a record, then a play sign: what you keep is light and stays, what you hear is dark and plays.
// icon.icon is the same drawing for macOS 26 and later, which makes the dark, clear and tinted ones from it.
import AppKit

let px = CommandLine.arguments.count > 2 ? Int(CommandLine.arguments[2])! : 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "icon.png"
let side = 1024.0, k = Double(px) / side
func rgb(_ x: Int, _ a: Double = 1) -> CGColor { CGColor(srgbRed: Double(x >> 16 & 255) / 255, green: Double(x >> 8 & 255) / 255, blue: Double(x & 255) / 255, alpha: a) }
let space = CGColorSpace(name: CGColorSpace.sRGB)!
let c = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0, space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
c.scaleBy(x: k, y: k)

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
let shape = plate(r, 185.4), mid = side / 2

c.saveGState()
c.setShadow(offset: CGSize(width: 0, height: -12 * k), blur: 28 * k, color: rgb(0, 0.3))
c.addPath(shape); c.setFillColor(rgb(0x2548d8)); c.fillPath()
c.restoreGState()

// The play sign is as long as a quarter turn of the record, so both halves cover the same area.
let round = r.width * 0.275, long = round * .pi / 2
// The cut is a sixth of the radius. Small, it is wider and lies on whole pixels, so that it never closes.
var cut = round / 6
var left = mid - (round + cut + long) / 2 + r.width * 0.0133 + round
if px <= 64 {
    cut = max(1, (round * (px < 32 ? 0.3 : 0.22) * k).rounded()) / k
    left = ((mid - (round + cut + long) / 2 + r.width * 0.0133 + round) * k).rounded() / k
}
c.setFillColor(rgb(0xf3f4f2))
c.move(to: CGPoint(x: left, y: mid + round)); c.addArc(center: CGPoint(x: left, y: mid), radius: round, startAngle: .pi / 2, endAngle: .pi * 3 / 2, clockwise: false); c.closePath(); c.fillPath()
c.setFillColor(rgb(0x0b0c0d))
c.move(to: CGPoint(x: left + cut, y: mid + round)); c.addLine(to: CGPoint(x: left + cut + long, y: mid)); c.addLine(to: CGPoint(x: left + cut, y: mid - round)); c.closePath(); c.fillPath()

let rep = NSBitmapImageRep(cgImage: c.makeImage()!)
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
