// Draws the iOS app icon into a macOS-shaped icon: the standard 824-point
// rounded square, centred on a 1024 canvas. Usage: make_icon <in.png> <out.png>
import AppKit

let args = CommandLine.arguments
guard let src = NSImage(contentsOfFile: args[1]) else { exit(1) }
let size = 1024, inset: CGFloat = 100, side = CGFloat(size) - 2 * inset
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
  bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
  colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
let rect = NSRect(x: inset, y: inset, width: side, height: side)
NSBezierPath(roundedRect: rect, xRadius: side * 0.225, yRadius: side * 0.225).addClip()
src.draw(in: rect)
NSGraphicsContext.current?.flushGraphics()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: args[2]))
