import AppKit

guard CommandLine.arguments.count == 2 else { fatalError("請提供 iconset 目錄") }
let destination = URL(fileURLWithPath: CommandLine.arguments[1])

// Nook Aperture. Optical weights and separation are adjusted at the final pixel size.
func rgb(_ hex: Int, alpha: CGFloat = 1) -> NSColor {
    NSColor(srgbRed: CGFloat(hex >> 16) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func drawIcon(pixels: Int, context: NSGraphicsContext) {
    let scale = CGFloat(pixels) / 1024
    let tiny = pixels == 16
    let small = pixels <= 32
    context.cgContext.clear(CGRect(x: 0, y: 0, width: pixels, height: pixels))
    context.cgContext.scaleBy(x: scale, y: scale)
    let inset: CGFloat = tiny ? 64 : small ? 92 : 100
    let radius: CGFloat = tiny ? 210 : small ? 192 : 185
    let rect = NSRect(x: 0, y: 0, width: 1024, height: 1024).insetBy(dx: inset, dy: inset)
    let face = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
    face.addClip()
    let colors = pixels >= 128 ? [0x0D3844, 0x156774, 0x239EA2] :
        (tiny ? [0x0F4D5C, 0x1B8289] : [0x0F4A58, 0x1E8B91])
    NSGradient(colors: colors.map { rgb($0) })!.draw(in: face, angle: -52)
    if pixels >= 128 {
        let point = NSPoint(x: 720, y: 780)
        NSGradient(starting: rgb(0x5FE3E0, alpha: 0.14), ending: rgb(0x5FE3E0, alpha: 0))!
            .draw(fromCenter: point, radius: 0, toCenter: point, radius: 360, options: [])
    }
    if pixels >= 64 {
        NSColor.white.withAlphaComponent(0.22).setStroke()
        let rim = NSBezierPath(roundedRect: rect.insetBy(dx: 2, dy: 2), xRadius: 183, yRadius: 183)
        rim.lineWidth = 3
        rim.stroke()
    }
    NSGraphicsContext.saveGraphicsState()
    if pixels >= 128 {
        let shadow = NSShadow()
        shadow.shadowColor = rgb(0x05242E, alpha: 0.28)
        shadow.shadowOffset = NSSize(width: 0, height: -10 * scale)
        shadow.shadowBlurRadius = 22 * scale
        shadow.set()
    }
    NSColor.white.set()
    let nook = NSBezierPath()
    let x: CGFloat = tiny ? 256 : 286
    let y: CGFloat = tiny ? 768 : 744
    nook.move(to: NSPoint(x: x, y: tiny ? 246 : 278))
    nook.line(to: NSPoint(x: x, y: y - 90))
    nook.curve(to: NSPoint(x: x + 90, y: y), controlPoint1: NSPoint(x: x, y: y - 34),
               controlPoint2: NSPoint(x: x + 34, y: y))
    nook.line(to: NSPoint(x: tiny ? 670 : 582, y: y))
    nook.lineWidth = tiny ? 118 : small ? 104 : pixels == 64 ? 100 : 92
    nook.lineCapStyle = .round
    nook.stroke()

    let arc = NSBezierPath()
    let tip = NSPoint(x: tiny ? 434 : 437, y: tiny ? 600 : 614)
    let thickness: CGFloat = tiny ? 38 : small ? 18 : 0
    arc.move(to: tip)
    arc.curve(to: NSPoint(x: tiny ? 794 : 761, y: tiny ? 229 : 267),
              controlPoint1: NSPoint(x: 574 + thickness, y: 563 + thickness),
              controlPoint2: NSPoint(x: 706 + thickness, y: 440 + thickness))
    arc.curve(to: tip, controlPoint1: NSPoint(x: 620 - thickness, y: 326 - thickness),
              controlPoint2: NSPoint(x: 492 - thickness, y: 456 - thickness))
    arc.close()
    if small { arc.fill() } else {
        NSGradient(starting: rgb(0xDDF6F4), ending: .white)!.draw(in: arc, angle: 135)
    }
    NSGraphicsContext.restoreGraphicsState()
    if tiny { return }
    rgb(0xF6C86E).setFill()
    if pixels < 128 {
        NSBezierPath(ovalIn: NSRect(x: 687, y: 699, width: 90, height: 90)).fill()
    } else {
        let star = NSBezierPath()
        let center = NSPoint(x: 736, y: 744)
        star.move(to: NSPoint(x: center.x, y: center.y + 73))
        for (a, b) in [(1, 0), (0, -1), (-1, 0), (0, 1)] {
            let dx = CGFloat(a), dy = CGFloat(b)
            star.curve(to: NSPoint(x: center.x + dx * 73, y: center.y + dy * 73),
                       controlPoint1: NSPoint(x: center.x + dx * 13 - dy * 24, y: center.y + dy * 13 + dx * 24),
                       controlPoint2: NSPoint(x: center.x + dx * 24 - dy * 13, y: center.y + dy * 24 + dx * 13))
        }
        star.close()
        star.fill()
    }
}

for size in [16, 32, 128, 256, 512] {
    for scale in [1, 2] {
        let pixels = size * scale
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: pixels,
            pixelsHigh: pixels, bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else {
            fatalError("無法建立圖示")
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.imageInterpolation = .high
        drawIcon(pixels: pixels, context: context)
        NSGraphicsContext.restoreGraphicsState()
        guard let data = bitmap.representation(using: .png, properties: [:]) else {
            fatalError("無法輸出圖示")
        }
        let suffix = scale == 2 ? "@2x" : ""
        try data.write(to: destination.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
