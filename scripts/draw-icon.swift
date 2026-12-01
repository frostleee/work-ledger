import AppKit

let side = 1024
let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
    let tile = NSBezierPath(roundedRect: NSRect(x: 96, y: 96, width: 832, height: 832), xRadius: 194, yRadius: 194)
    NSGradient(starting: NSColor(srgbRed: 0.18, green: 0.40, blue: 0.87, alpha: 1),
               ending: NSColor(srgbRed: 0.03, green: 0.12, blue: 0.33, alpha: 1))!.draw(in: tile, angle: -56)
    NSColor.white.withAlphaComponent(0.13).setStroke()
    tile.lineWidth = 6
    tile.stroke()

    let dial = NSBezierPath(ovalIn: NSRect(x: 327, y: 322, width: 370, height: 370))
    dial.lineWidth = 38
    NSColor.white.withAlphaComponent(0.94).setStroke()
    dial.stroke()

    let hands = NSBezierPath()
    hands.move(to: NSPoint(x: 512, y: 592))
    hands.line(to: NSPoint(x: 512, y: 507))
    hands.line(to: NSPoint(x: 589, y: 466))
    hands.lineWidth = 34
    hands.lineCapStyle = .round
    hands.lineJoinStyle = .round
    NSColor(srgbRed: 0.45, green: 0.89, blue: 1, alpha: 1).setStroke()
    hands.stroke()
    return true
}
let bitmap = NSBitmapImageRep(data: image.tiffRepresentation!)!
try bitmap.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: CommandLine.arguments[1]))
