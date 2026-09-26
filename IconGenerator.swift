import AppKit

let size = 1024
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size, bitsPerSample: 8,
                           samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB,
                           bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

let background = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: 185, yRadius: 185)
NSGradient(starting: NSColor(calibratedRed: 0.40, green: 0.76, blue: 0.99, alpha: 1),
           ending: NSColor(calibratedRed: 0.12, green: 0.44, blue: 0.86, alpha: 1))!.draw(in: background, angle: -90)

let pageRect = NSRect(x: 245, y: 175, width: 534, height: 610)
let page = NSBezierPath(roundedRect: pageRect, xRadius: 38, yRadius: 38)
NSGraphicsContext.saveGraphicsState()
let shadow = NSShadow()
shadow.shadowColor = NSColor(white: 0, alpha: 0.28)
shadow.shadowOffset = NSSize(width: 0, height: -14)
shadow.shadowBlurRadius = 30
shadow.set()
NSColor.white.setFill()
page.fill()
NSGraphicsContext.restoreGraphicsState()

NSGraphicsContext.saveGraphicsState()
page.addClip()
NSColor(calibratedRed: 0.16, green: 0.50, blue: 0.93, alpha: 1).setFill()
NSRect(x: pageRect.minX, y: 690, width: pageRect.width, height: 95).fill()
NSGraphicsContext.restoreGraphicsState()

NSColor(calibratedRed: 0.72, green: 0.83, blue: 0.95, alpha: 1).setFill()
for i in 0..<6 {
    NSBezierPath(roundedRect: NSRect(x: 300, y: 600 - i * 68, width: i == 5 ? 250 : 424, height: 14),
                 xRadius: 7, yRadius: 7).fill()
}

NSColor(white: 0.28, alpha: 1).setStroke()
for i in 0..<6 {
    let ring = NSBezierPath(roundedRect: NSRect(x: 300 + CGFloat(i) * 80, y: 715, width: 34, height: 110),
                            xRadius: 17, yRadius: 17)
    ring.lineWidth = 14
    ring.stroke()
}

NSGraphicsContext.restoreGraphicsState()
try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
