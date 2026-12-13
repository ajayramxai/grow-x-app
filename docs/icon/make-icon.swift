// Draws the Routine app icon (1024 px) in three appearances: any (dark glass background),
// dark (transparent background) and tinted (grayscale on transparent), plus a preview sheet.
// Run: swift docs/icon/make-icon.swift <out-dir>
import AppKit
import CoreGraphics

let S: CGFloat = 1024
let out = CommandLine.arguments.count > 1 ? CommandLine.arguments[1] : "."
let glyph = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "chevrons"

func color(_ hex: UInt32, _ a: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
            blue: CGFloat(hex & 0xFF) / 255, alpha: a)
}

enum Mode { case any, dark, tinted }

func draw(_ mode: Mode, in ctx: CGContext) {
    let cs = CGColorSpace(name: CGColorSpace.sRGB)!
    // Background (only the default icon has one; dark/tinted let iOS supply it)
    if mode == .any {
        let bg = CGGradient(colorsSpace: cs, colors: [color(0x2C2C30), color(0x0B0B0D)] as CFArray, locations: [0, 1])!
        ctx.drawLinearGradient(bg, start: CGPoint(x: S / 2, y: S), end: CGPoint(x: S / 2, y: 0), options: [])
        // soft top sheen, like glass
        let sheen = CGGradient(colorsSpace: cs, colors: [color(0xFFFFFF, 0.10), color(0xFFFFFF, 0)] as CFArray, locations: [0, 1])!
        ctx.drawRadialGradient(sheen, startCenter: CGPoint(x: S / 2, y: S * 1.02), startRadius: 0,
                               endCenter: CGPoint(x: S / 2, y: S * 1.02), endRadius: S * 0.78, options: [])
    }

    let c = CGPoint(x: S / 2, y: S / 2)
    let r: CGFloat = 292, w: CGFloat = 118
    // Track
    ctx.setLineWidth(w)
    ctx.setStrokeColor(mode == .tinted ? color(0xFFFFFF, 0.22) : color(0xFFFFFF, 0.11))
    ctx.addArc(center: c, radius: r, startAngle: 0, endAngle: .pi * 2, clockwise: false)
    ctx.strokePath()

    // Progress arc: 76 % clockwise from the top, warm yellow sweep, round caps
    let start = CGFloat.pi / 2                      // top (CG y-up)
    let end = start - 2 * .pi * 0.76                 // clockwise
    let arc = CGMutablePath()
    arc.addArc(center: c, radius: r, startAngle: start, endAngle: end, clockwise: true)
    let stroked = arc.copy(strokingWithWidth: w, lineCap: .round, lineJoin: .round, miterLimit: 10)

    // shadow under the leading cap (Fitness-style depth)
    if mode != .tinted {
        ctx.saveGState()
        let tip = CGPoint(x: c.x + r * cos(end), y: c.y + r * sin(end))
        ctx.setShadow(offset: CGSize(width: -10, height: -14), blur: 28, color: color(0x000000, 0.55))
        ctx.setFillColor(color(0xFFC800))
        ctx.addEllipse(in: CGRect(x: tip.x - w / 2, y: tip.y - w / 2, width: w, height: w))
        ctx.fillPath()
        ctx.restoreGState()
    }

    ctx.saveGState()
    ctx.addPath(stroked)
    ctx.clip()
    if mode == .tinted {
        ctx.setFillColor(color(0xFFFFFF))
        ctx.fill(CGRect(x: 0, y: 0, width: S, height: S))
    } else {
        let g = CGGradient(colorsSpace: cs, colors: [color(0xFFE766), color(0xFFD60A), color(0xFFB300)] as CFArray,
                           locations: [0, 0.55, 1])!
        ctx.drawLinearGradient(g, start: CGPoint(x: S * 0.25, y: S * 0.9), end: CGPoint(x: S * 0.8, y: S * 0.12), options: [])
    }
    ctx.restoreGState()

    // Centre glyph
    let g = CGMutablePath()
    var lw: CGFloat = 58
    switch glyph {
    case "arrow":
        g.move(to: CGPoint(x: c.x, y: c.y - 118)); g.addLine(to: CGPoint(x: c.x, y: c.y + 112))
        g.move(to: CGPoint(x: c.x - 96, y: c.y + 26)); g.addLine(to: CGPoint(x: c.x, y: c.y + 122)); g.addLine(to: CGPoint(x: c.x + 96, y: c.y + 26))
    case "trend":
        lw = 54
        g.move(to: CGPoint(x: c.x - 120, y: c.y - 78)); g.addLine(to: CGPoint(x: c.x - 34, y: c.y + 8))
        g.addLine(to: CGPoint(x: c.x + 18, y: c.y - 40)); g.addLine(to: CGPoint(x: c.x + 118, y: c.y + 76))
        g.move(to: CGPoint(x: c.x + 40, y: c.y + 84)); g.addLine(to: CGPoint(x: c.x + 122, y: c.y + 80)); g.addLine(to: CGPoint(x: c.x + 118, y: c.y - 2))
    default: // two stacked chevrons: "level up"
        lw = 56
        for dy in [CGFloat(-62), 58] {
            g.move(to: CGPoint(x: c.x - 104, y: c.y + dy - 50)); g.addLine(to: CGPoint(x: c.x, y: c.y + dy + 42)); g.addLine(to: CGPoint(x: c.x + 104, y: c.y + dy - 50))
        }
    }
    ctx.setLineCap(.round)
    ctx.setLineJoin(.round)
    ctx.setLineWidth(lw)
    ctx.setStrokeColor(mode == .tinted ? color(0xFFFFFF, 0.9) : color(0xFFFFFF))
    ctx.addPath(g)
    ctx.strokePath()
}

func render(_ mode: Mode, size: CGFloat = S) -> CGImage {
    let ctx = CGContext(data: nil, width: Int(size), height: Int(size), bitsPerComponent: 8, bytesPerRow: 0,
                        space: CGColorSpace(name: CGColorSpace.sRGB)!,
                        bitmapInfo: mode == .any ? CGImageAlphaInfo.noneSkipLast.rawValue : CGImageAlphaInfo.premultipliedLast.rawValue)!
    ctx.scaleBy(x: size / S, y: size / S)
    draw(mode, in: ctx)
    return ctx.makeImage()!
}

func save(_ img: CGImage, _ name: String) {
    let rep = NSBitmapImageRep(cgImage: img)
    try! rep.representation(using: .png, properties: [:])!.write(to: URL(fileURLWithPath: out + "/" + name))
    print("wrote", name)
}

save(render(.any), "icon-1024.png")
save(render(.dark), "icon-dark-1024.png")
save(render(.tinted), "icon-tinted-1024.png")

// Preview: the three looks as iOS would mask them, on wallpaper-like backgrounds.
let pw: CGFloat = 1500, ph: CGFloat = 620
let pctx = CGContext(data: nil, width: Int(pw), height: Int(ph), bitsPerComponent: 8, bytesPerRow: 0,
                     space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)!
let cs = CGColorSpace(name: CGColorSpace.sRGB)!
let wall = CGGradient(colorsSpace: cs, colors: [color(0x3A4A6B), color(0x161A24)] as CFArray, locations: [0, 1])!
pctx.drawLinearGradient(wall, start: CGPoint(x: 0, y: ph), end: CGPoint(x: pw, y: 0), options: [])
let iconSize: CGFloat = 360
for (i, mode) in [Mode.any, .dark, .tinted].enumerated() {
    let x = 120 + CGFloat(i) * 460, y: CGFloat = 150
    let rect = CGRect(x: x, y: y, width: iconSize, height: iconSize)
    let squircle = CGPath(roundedRect: rect, cornerWidth: iconSize * 0.225, cornerHeight: iconSize * 0.225, transform: nil)
    pctx.saveGState()
    pctx.addPath(squircle); pctx.clip()
    if mode != .any {
        // iOS supplies a dark backdrop for dark / tinted icons
        let dbg = CGGradient(colorsSpace: cs, colors: [color(0x2A2A2C), color(0x121214)] as CFArray, locations: [0, 1])!
        pctx.drawLinearGradient(dbg, start: CGPoint(x: x, y: y + iconSize), end: CGPoint(x: x, y: y), options: [])
    }
    var img = render(mode, size: iconSize)
    if mode == .tinted {
        // simulate a tint (iOS multiplies luminance by the chosen colour)
        let tctx = CGContext(data: nil, width: Int(iconSize), height: Int(iconSize), bitsPerComponent: 8, bytesPerRow: 0,
                             space: cs, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        tctx.draw(img, in: CGRect(x: 0, y: 0, width: iconSize, height: iconSize))
        tctx.setBlendMode(.sourceAtop)
        tctx.setFillColor(color(0x7FD3FF))
        tctx.fill(CGRect(x: 0, y: 0, width: iconSize, height: iconSize))
        img = tctx.makeImage()!
    }
    pctx.draw(img, in: rect)
    pctx.restoreGState()
}
save(pctx.makeImage()!, "icon-preview.png")
