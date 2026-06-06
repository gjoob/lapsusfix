import AppKit
import CoreText

// Renders a single square PNG: a macOS-style squircle filled with `bgHex`, and a
// centered rounded-bold "L" in `fgHex". Used to produce app-icon drafts and the
// final 1024px master that iconutil turns into AppIcon.icns. c.
// usage: make_icon <size> <bgHex> <fgHex> <outPath>

func color(_ hex: String) -> NSColor {
    var h = hex
    if h.hasPrefix("#") { h.removeFirst() }
    var v: UInt64 = 0
    Scanner(string: h).scanHexInt64(&v)
    let r = CGFloat((v >> 16) & 0xFF) / 255.0
    let g = CGFloat((v >> 8) & 0xFF) / 255.0
    let b = CGFloat(v & 0xFF) / 255.0
    return NSColor(srgbRed: r, green: g, blue: b, alpha: 1.0)
}

let args = CommandLine.arguments
guard args.count == 5, let size = Int(args[1]) else {
    FileHandle.standardError.write(Data("usage: make_icon <size> <bgHex> <fgHex> <outPath>\n".utf8))
    exit(2)
}
let S = CGFloat(size)
let bg = color(args[2])
let fg = color(args[3])
let outPath = args[4]

guard let rep = NSBitmapImageRep(
    bitmapDataPlanes: nil, pixelsWide: size, pixelsHigh: size,
    bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
    colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0
) else { exit(1) }
rep.size = NSSize(width: S, height: S)

NSGraphicsContext.saveGraphicsState()
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)

// Transparent canvas; the squircle leaves a small margin like native mac icons. c.
NSColor.clear.set()
NSRect(x: 0, y: 0, width: S, height: S).fill()

let inset = S * 0.06
let rect = NSRect(x: inset, y: inset, width: S - 2 * inset, height: S - 2 * inset)
let radius = rect.width * 0.2237   // continuous-corner approximation. c.
let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
bg.set()
path.fill()

// Rounded-bold "L", geometrically centered in the canvas. c.
let fontSize = rect.width * 0.62
let baseFont = NSFont.systemFont(ofSize: fontSize, weight: .bold)
let font: NSFont
if let d = baseFont.fontDescriptor.withDesign(.rounded) {
    font = NSFont(descriptor: d, size: fontSize) ?? baseFont
} else {
    font = baseFont
}
let str = NSAttributedString(string: "L", attributes: [.font: font])
let cg = NSGraphicsContext.current!.cgContext
let line = CTLineCreateWithAttributedString(str as CFAttributedString)
// Center the glyph's actual ink box (not the typographic line box, whose empty
// descender space would push a cap-height "L" visually high). c.
let ink = CTLineGetImageBounds(line, cg)
cg.setFillColor(fg.cgColor)
cg.textMatrix = .identity
cg.textPosition = CGPoint(x: S / 2 - ink.midX, y: S / 2 - ink.midY)
CTLineDraw(line, cg)

NSGraphicsContext.restoreGraphicsState()

guard let data = rep.representation(using: .png, properties: [:]) else { exit(1) }
do {
    try data.write(to: URL(fileURLWithPath: outPath))
} catch {
    FileHandle.standardError.write(Data("write failed: \(error)\n".utf8))
    exit(1)
}
