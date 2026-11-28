import AppKit

enum MenuBarCircuitIcon {
    static func image(isRemoteActive: Bool, esp32Reachable: Bool) -> NSImage {
        let size = NSSize(width: 18, height: 18)
        let img = NSImage(size: size, flipped: false) { _ in
            let color: NSColor
            if isRemoteActive {
                color = .systemGreen
            } else if !esp32Reachable {
                color = .systemRed
            } else {
                color = .black
            }

            color.setStroke()
            color.setFill()

            // Outer PCB board outline
            let boardRect = NSRect(x: 2.0, y: 2.0, width: 14.0, height: 14.0)
            let boardPath = NSBezierPath(roundedRect: boardRect, xRadius: 2.5, yRadius: 2.5)
            boardPath.lineWidth = 1.35
            boardPath.stroke()

            // Center IC chip
            let chipRect = NSRect(x: 6.5, y: 6.5, width: 5.0, height: 5.0)
            let chipPath = NSBezierPath(roundedRect: chipRect, xRadius: 0.8, yRadius: 0.8)
            chipPath.lineWidth = 1.2
            if isRemoteActive {
                chipPath.fill()
            } else {
                chipPath.stroke()
            }

            // Circuit traces from IC chip to vias/pads
            let traces = NSBezierPath()
            traces.lineWidth = 1.15
            traces.lineCapStyle = .round
            traces.lineJoinStyle = .round

            // Top-left & top-right traces
            traces.move(to: NSPoint(x: 7.7, y: 11.5))
            traces.line(to: NSPoint(x: 7.7, y: 13.5))
            traces.line(to: NSPoint(x: 5.2, y: 13.5))

            traces.move(to: NSPoint(x: 10.3, y: 11.5))
            traces.line(to: NSPoint(x: 10.3, y: 13.5))
            traces.line(to: NSPoint(x: 12.8, y: 13.5))

            // Bottom-left & bottom-right traces
            traces.move(to: NSPoint(x: 7.7, y: 6.5))
            traces.line(to: NSPoint(x: 7.7, y: 4.5))
            traces.line(to: NSPoint(x: 5.2, y: 4.5))

            traces.move(to: NSPoint(x: 10.3, y: 6.5))
            traces.line(to: NSPoint(x: 10.3, y: 4.5))
            traces.line(to: NSPoint(x: 12.8, y: 4.5))

            // Side traces
            traces.move(to: NSPoint(x: 6.5, y: 9.0))
            traces.line(to: NSPoint(x: 4.3, y: 9.0))

            traces.move(to: NSPoint(x: 11.5, y: 9.0))
            traces.line(to: NSPoint(x: 13.7, y: 9.0))
            traces.stroke()

            // Circular solder pads (vias)
            let padCenters = [
                NSPoint(x: 4.8, y: 13.5),
                NSPoint(x: 13.2, y: 13.5),
                NSPoint(x: 4.8, y: 4.5),
                NSPoint(x: 13.2, y: 4.5),
                NSPoint(x: 4.1, y: 9.0),
                NSPoint(x: 13.9, y: 9.0)
            ]
            for center in padCenters {
                let pad = NSRect(x: center.x - 0.9, y: center.y - 0.9, width: 1.8, height: 1.8)
                NSBezierPath(ovalIn: pad).fill()
            }

            return true
        }

        img.isTemplate = !isRemoteActive && esp32Reachable
        return img
    }
}
