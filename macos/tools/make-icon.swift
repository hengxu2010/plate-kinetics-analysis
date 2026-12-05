// Draws the program's icon for macOS - the Windows program's icon (tools/make-icon.ps1 there: a teal tile with a small
// plate of wells, a few of them lit along a rising diagonal) on the macOS grid (the tile 824 of 1024, rounded, with a
// soft shadow) - at every size of an .iconset:
//   swiftc -o make-icon make-icon.swift && ./make-icon AppIcon.iconset && iconutil -c icns AppIcon.iconset
import AppKit

let out = URL(fileURLWithPath: CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "AppIcon.iconset", isDirectory: true)
try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
let teal = NSColor(srgbRed: 7 / 255, green: 118 / 255, blue: 130 / 255, alpha: 1)

func draw(_ px: Int) -> Data {
    let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: px, pixelsHigh: px, bitsPerSample: 8, samplesPerPixel: 4,
                               hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
    let s = CGFloat(px)
    let inset = s * 100 / 1024, w = s - 2 * inset, radius = w * 0.225
    let tile = NSBezierPath(roundedRect: NSRect(x: inset, y: inset, width: w, height: w), xRadius: radius, yRadius: radius)
    if px >= 64 {
        let shadow = NSShadow()
        shadow.shadowColor = NSColor(white: 0, alpha: 0.28)
        shadow.shadowBlurRadius = s * 0.02
        shadow.shadowOffset = NSSize(width: 0, height: -s * 0.008)
        shadow.set()
    }
    teal.setFill()
    tile.fill()
    NSShadow().set()
    // the wells: 3 x 3 on small icons, 4 x 4 from 32 px up; rows counted from the top
    let n = px < 32 ? 3 : 4
    let lit: Set<String> = n == 3 ? ["2,0", "1,1", "0,2", "2,1"] : ["3,0", "2,1", "1,2", "3,1", "2,2", "0,3"]
    let pad = inset + w * 0.22, step = (w - 2 * w * 0.22) / CGFloat(n - 1), dot = max(1.6, step * 0.62)
    for row in 0..<n {
        for col in 0..<n {
            let cx = pad + CGFloat(col) * step, cy = s - (pad + CGFloat(row) * step)
            NSColor(white: 1, alpha: lit.contains(String(row) + "," + String(col)) ? 1 : 0.37).setFill()
            NSBezierPath(ovalIn: NSRect(x: cx - dot / 2, y: cy - dot / 2, width: dot, height: dot)).fill()
        }
    }
    NSGraphicsContext.restoreGraphicsState()
    return rep.representation(using: .png, properties: [:])!
}

for (name, px) in [("icon_16x16", 16), ("icon_16x16@2x", 32), ("icon_32x32", 32), ("icon_32x32@2x", 64), ("icon_128x128", 128),
                   ("icon_128x128@2x", 256), ("icon_256x256", 256), ("icon_256x256@2x", 512), ("icon_512x512", 512), ("icon_512x512@2x", 1024)] {
    try draw(px).write(to: out.appendingPathComponent(name + ".png"))
}
print("drew " + out.path)
