// Respiro: an open ring with a single breath of space. Usage: generate-icon.swift <out.png> <mac|ios|layer|bg> <light|dark|tinted>
// mac = tile on the Apple grid with transparent margin; ios = opaque full-bleed square; layer = transparent mark only and bg = tile only, both for the Icon Composer file.
import AppKit
func c(_ v: UInt32, _ a: CGFloat = 1) -> CGColor { CGColor(srgbRed: CGFloat((v>>16)&255)/255, green: CGFloat((v>>8)&255)/255, blue: CGFloat(v&255)/255, alpha: a) }
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
func lin(_ cg: CGContext, _ cols: [CGColor], _ from: CGPoint, _ to: CGPoint) {
    cg.drawLinearGradient(CGGradient(colorsSpace: cs, colors: cols as CFArray, locations: nil)!, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
let out = CommandLine.arguments[1]
let target = CommandLine.arguments[2]
let style = CommandLine.arguments[3]
let ios = target == "ios", layer = target == "layer", bgOnly = target == "bg"
let dark = style == "dark", tinted = style == "tinted"

struct Palette { let tile: [CGColor]; let glow: CGColor; let ring: [CGColor]; let dotShadow: CGColor; let ringShadow: CGColor; let base: CGColor }
let p: Palette = dark
    ? Palette(tile: [c(0x1B2D63), c(0x0B1430), c(0x050914)], glow: c(0x4D8DFF, 0.30), ring: [c(0xD6F1FF), c(0x6CC2FF)], dotShadow: c(0x0A84FF, 0.55), ringShadow: c(0x0A84FF, 0.50), base: c(0x0B1430))
    : tinted
    ? Palette(tile: [c(0x3A3A3C), c(0x1C1C1E), c(0x000000)], glow: c(0xFFFFFF, 0.10), ring: [c(0xFFFFFF), c(0xC7C7CC)], dotShadow: c(0x000000, 0.5), ringShadow: c(0x000000, 0.5), base: c(0x1C1C1E))
    : Palette(tile: [c(0x6CD4FF), c(0x2D8CFF), c(0x1F5BEA)], glow: c(0xFFFFFF, 0.38), ring: [c(0xFFFFFF), c(0xDCEBFF)], dotShadow: c(0x0B2A8A, 0.4), ringShadow: c(0x0B2A8A, 0.45), base: c(0x0A6CFF))

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
let ctx = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = ctx
let cg = ctx.cgContext
let rect = target == "mac" ? CGRect(x: 100, y: 100, width: 824, height: 824) : CGRect(x: 0, y: 0, width: 1024, height: 1024)
if !layer {
    let tile = CGPath(roundedRect: rect, cornerWidth: target == "mac" ? 185 : 0, cornerHeight: target == "mac" ? 185 : 0, transform: nil)
    if target == "mac" {
        cg.saveGState(); cg.setShadow(offset: CGSize(width: 0, height: -12), blur: 30, color: c(0x000000, 0.30))
        cg.addPath(tile); cg.setFillColor(p.base); cg.fillPath(); cg.restoreGState()
    }
    cg.saveGState(); cg.addPath(tile); cg.clip()
    lin(cg, p.tile, CGPoint(x: 300, y: rect.maxY), CGPoint(x: 724, y: rect.minY))
    let glow = CGGradient(colorsSpace: cs, colors: [p.glow, p.glow.copy(alpha: 0)!] as CFArray, locations: nil)!
    cg.drawRadialGradient(glow, startCenter: CGPoint(x: 400, y: rect.maxY - 40), startRadius: 0, endCenter: CGPoint(x: 400, y: rect.maxY - 40), endRadius: 620, options: [])
}
if bgOnly { NSGraphicsContext.restoreGraphicsState(); try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out)); exit(0) }
let k: CGFloat = target == "mac" ? 1.0 : 1.22
let ctr = CGPoint(x: 512, y: 512)
let R: CGFloat = 215 * k, W: CGFloat = 118 * k
let half = 36 * CGFloat.pi / 180, mid = CGFloat.pi / 4
let arc = CGMutablePath(); arc.addArc(center: ctr, radius: R, startAngle: mid + half, endAngle: mid - half + 2 * .pi, clockwise: false)
let ring = arc.copy(strokingWithWidth: W, lineCap: .round, lineJoin: .round, miterLimit: 10)
let dot = CGPoint(x: ctr.x + cos(mid) * (R + 10 * k), y: ctr.y + sin(mid) * (R + 10 * k)), dr = 34 * k
let dotRect = CGRect(x: dot.x - dr, y: dot.y - dr, width: 2 * dr, height: 2 * dr)
cg.saveGState()
if !layer { cg.setShadow(offset: CGSize(width: 0, height: -16), blur: 34, color: p.ringShadow) }
cg.addPath(ring); cg.setFillColor(p.ring[0]); cg.fillPath(); cg.restoreGState()
cg.saveGState(); cg.addPath(ring); cg.clip()
lin(cg, p.ring, CGPoint(x: 512, y: 512 + R + W), CGPoint(x: 512, y: 512 - R - W)); cg.restoreGState()
cg.saveGState()
if !layer { cg.setShadow(offset: CGSize(width: 0, height: -8), blur: 18, color: p.dotShadow) }
cg.addEllipse(in: dotRect); cg.setFillColor(p.ring[0]); cg.fillPath(); cg.restoreGState()
if !layer { cg.restoreGState() }
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out))
