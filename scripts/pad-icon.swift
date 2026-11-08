// Centra un icono de 824 px en un lienzo de 1024 con sombra, para el respaldo AppIcon.icns. Usage: pad-icon.swift <in.png> <out.png>
import AppKit
let img = NSImage(contentsOfFile: CommandLine.arguments[1])!
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1024, pixelsHigh: 1024, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState(); NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let sh = NSShadow(); sh.shadowOffset = NSSize(width: 0, height: -12); sh.shadowBlurRadius = 28; sh.shadowColor = NSColor.black.withAlphaComponent(0.3); sh.set()
img.draw(in: NSRect(x: 100, y: 100, width: 824, height: 824))
NSGraphicsContext.restoreGraphicsState()
try rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
