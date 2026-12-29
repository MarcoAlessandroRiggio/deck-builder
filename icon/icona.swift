// Disegna l'icona delle app. Lo usa icon/make-icons.sh: icona <mac|iphone> <lato> <file.png>
// Su iPhone il fondo riempie il quadrato ed è opaco: gli angoli li arrotonda iOS.
import AppKit

func rgb(_ h: Int, _ a: CGFloat = 1) -> NSColor { NSColor(srgbRed: CGFloat(h >> 16 & 255)/255, green: CGFloat(h >> 8 & 255)/255, blue: CGFloat(h & 255)/255, alpha: a) }
let fire = rgb(0xD9482B), water = rgb(0x2878C8), air = rgb(0x7A8FB8), earth = rgb(0x4F8A3C), gold = rgb(0xD8B36A), paper = rgb(0xF6EEDC)
func triangle(_ c: NSPoint, _ w: CGFloat, up: Bool, barred: Bool, _ color: NSColor, line: CGFloat) {
    let h = w * 0.88, s: CGFloat = up ? 1 : -1
    let p = NSBezierPath()
    p.move(to: NSPoint(x: c.x - w/2, y: c.y - s*h/2)); p.line(to: NSPoint(x: c.x + w/2, y: c.y - s*h/2)); p.line(to: NSPoint(x: c.x, y: c.y + s*h/2)); p.close()
    p.lineWidth = line; p.lineJoinStyle = .round; color.withAlphaComponent(0.18).setFill(); p.fill(); color.setStroke(); p.stroke()
    if barred { let b = NSBezierPath(); let y = c.y + s*h*0.08; b.move(to: NSPoint(x: c.x - w*0.40, y: y)); b.line(to: NSPoint(x: c.x + w*0.40, y: y)); b.lineWidth = line*0.9; b.lineCapStyle = .round; b.stroke() }
}
func card(_ angle: CGFloat, _ pivot: NSPoint, _ size: NSSize, _ fill: NSColor, _ edge: NSColor, _ inside: () -> Void) {
    NSGraphicsContext.saveGraphicsState()
    let t = NSAffineTransform(); t.translateX(by: pivot.x, yBy: pivot.y); t.rotate(byDegrees: angle); t.concat()
    let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.4); sh.shadowBlurRadius = 26; sh.shadowOffset = NSSize(width: 0, height: -10)
    let r = NSBezierPath(roundedRect: NSRect(x: -size.width/2, y: 0, width: size.width, height: size.height), xRadius: 36, yRadius: 36)
    NSGraphicsContext.saveGraphicsState(); sh.set(); fill.setFill(); r.fill(); NSGraphicsContext.restoreGraphicsState()
    r.lineWidth = 10; edge.setStroke(); r.stroke(); inside()
    NSGraphicsContext.restoreGraphicsState()
}
let a = CommandLine.arguments, side = Int(a[2])!
let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep); let g = NSGraphicsContext.current!.cgContext
g.scaleBy(x: CGFloat(side)/1024, y: CGFloat(side)/1024)
let phone = a[1] == "iphone"
if phone {
    // Lo stesso disegno, ingrandito finché il fondo (824 su 1024) riempie il quadrato.
    let zoom: CGFloat = 1024.0 / 824
    g.translateBy(x: 512, y: 512); g.scaleBy(x: zoom, y: zoom); g.translateBy(x: -512, y: -512)
}
let corner: CGFloat = phone ? 0 : 186
let plate = NSBezierPath(roundedRect: NSRect(x: 100, y: 100, width: 824, height: 824), xRadius: corner, yRadius: corner)
NSGraphicsContext.saveGraphicsState(); let sh = NSShadow(); sh.shadowColor = NSColor.black.withAlphaComponent(0.35); sh.shadowBlurRadius = 24; sh.shadowOffset = NSSize(width: 0, height: -10); sh.set(); NSColor.black.setFill(); plate.fill(); NSGraphicsContext.restoreGraphicsState()
let bg = NSGradient(starting: rgb(0x3A3470), ending: rgb(0x15132E))!
bg.draw(in: plate, angle: -90)
plate.setClip()
let pivot = NSPoint(x: 512, y: 203), size = NSSize(width: 372, height: 540)
card(20, pivot, size, rgb(0x8C3B2E), gold) {}
card(-20, pivot, size, rgb(0x28587F), gold) {}
card(0, NSPoint(x: 512, y: 235), size, paper, gold) {
    triangle(NSPoint(x: -84, y: 372), 124, up: true, barred: false, fire, line: 20)
    triangle(NSPoint(x: 84, y: 372), 124, up: false, barred: false, water, line: 20)
    triangle(NSPoint(x: -84, y: 178), 124, up: true, barred: true, air, line: 20)
    triangle(NSPoint(x: 84, y: 178), 124, up: false, barred: true, earth, line: 20)
}
NSGraphicsContext.current!.flushGraphics()
var image = rep.cgImage!
if phone {
    // L'App Store e iOS vogliono un'icona senza trasparenza.
    let flat = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
    flat.draw(image, in: CGRect(x: 0, y: 0, width: side, height: side))
    image = flat.makeImage()!
}
try! NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:])!.write(to: URL(filePath: a[3]))
