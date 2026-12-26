// Renders icon.svg into an .iconset folder, plus preview.png with the small sizes on light and dark.
import AppKit
let a = CommandLine.arguments
let svg = NSImage(contentsOfFile: a[1])!
func png(_ w: Int, _ h: Int, _ path: String, _ draw: () -> Void) {
  let r = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
  NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: r); NSGraphicsContext.current!.imageInterpolation = .high
  draw(); try! r.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: path))
}
for s in [16, 32, 128, 256, 512] { for k in [1, 2] {
  png(s*k, s*k, "\(a[2])/icon_\(s)x\(s)\(k == 2 ? "@2x" : "").png") { svg.draw(in: NSRect(x: 0, y: 0, width: s*k, height: s*k)) }
} }
png(1000, 640, a[3]) {
  for (i, c) in [NSColor(white: 0.93, alpha: 1), NSColor(white: 0.12, alpha: 1)].enumerated() {
    c.setFill(); NSRect(x: i*500, y: 0, width: 500, height: 640).fill()
    svg.draw(in: NSRect(x: i*500+10, y: 150, width: 480, height: 480))
    var x = i*500+60; for s in [128, 64, 32, 16] { svg.draw(in: NSRect(x: x, y: 15, width: s, height: s)); x += s+30 }
  }
}
