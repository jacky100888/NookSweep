import AppKit

@MainActor
enum AppIcon {
    static let menuBarImage: NSImage = {
        let image = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            NSColor.black.setStroke()
            NSColor.black.setFill()
            let mark = NSBezierPath()
            mark.move(to: NSPoint(x: 3.5, y: 3.5))
            mark.line(to: NSPoint(x: 3.5, y: 12.2))
            mark.curve(to: NSPoint(x: 6.3, y: 15), controlPoint1: NSPoint(x: 3.5, y: 14),
                       controlPoint2: NSPoint(x: 4.5, y: 15))
            mark.line(to: NSPoint(x: 14.2, y: 15))
            mark.lineWidth = 2.2
            mark.lineCapStyle = .round
            mark.stroke()
            let arc = NSBezierPath()
            arc.move(to: NSPoint(x: 7, y: 11.4))
            arc.curve(to: NSPoint(x: 15, y: 3.1), controlPoint1: NSPoint(x: 10.8, y: 10.5),
                      controlPoint2: NSPoint(x: 14.1, y: 7))
            arc.curve(to: NSPoint(x: 7, y: 11.4), controlPoint1: NSPoint(x: 11.2, y: 4.1),
                      controlPoint2: NSPoint(x: 8.1, y: 7.8))
            arc.close()
            arc.fill()
            return true
        }
        image.isTemplate = true
        image.accessibilityDescription = "NookSweep"
        return image
    }()

    static let image: NSImage = {
        if let url = Bundle.main.url(forResource: "NookSweep", withExtension: "icns"),
           let image = NSImage(contentsOf: url) { return image }
        return NSApplication.shared.applicationIconImage
    }()
}
