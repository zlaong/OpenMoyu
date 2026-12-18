import AppKit

/// 菜单栏单色小鱼（18×18 pt，模板图）
/// 干活中：身后速度线，两帧左右错开；思考中：头顶问号；整理中：纸页；
/// 等你 / 完成 / 出错：右上角感叹号、对勾、叉；离线：空心小鱼
enum MenuBarIcon {
    private static var cache: [String: NSImage] = [:]

    static func image(_ mood: Mood, frame: Bool) -> NSImage {
        let key = "\(mood.rawValue)|\(frame)"
        if let cached = cache[key] { return cached }
        let img = NSImage(size: NSSize(width: 18, height: 18), flipped: false) { _ in
            draw(mood, frame: frame)
            return true
        }
        img.isTemplate = true
        cache[key] = img
        return img
    }

    static func draw(_ mood: Mood, frame: Bool) {
        guard let cg = NSGraphicsContext.current?.cgContext else { return }
        let ink = NSColor.black
        ink.setFill()
        ink.setStroke()
        let hollow = mood == .offline

        if mood == .working {
            let shift: CGFloat = frame ? 0.8 : 0
            let lines = NSBezierPath()
            lines.move(to: NSPoint(x: 0.6 + shift, y: 7.6))
            lines.line(to: NSPoint(x: 2.2 + shift, y: 7.6))
            lines.move(to: NSPoint(x: 1.2 + shift, y: 11.0))
            lines.line(to: NSPoint(x: 2.6 + shift, y: 11.0))
            lines.lineWidth = 1.3
            lines.lineCapStyle = .round
            lines.stroke()
        }

        let tail = NSBezierPath()
        tail.move(to: NSPoint(x: 12.2, y: 8.3))
        tail.line(to: NSPoint(x: 16.6, y: 4.6))
        tail.line(to: NSPoint(x: 16.6, y: 12.0))
        tail.close()
        let body = NSBezierPath(ovalIn: NSRect(x: 3, y: 4.5, width: 10, height: 7.5))
        let fin = NSBezierPath()
        fin.move(to: NSPoint(x: 6.2, y: 11.2))
        fin.line(to: NSPoint(x: 8, y: 14.6))
        fin.line(to: NSPoint(x: 9.8, y: 11.2))
        fin.close()
        for p in [tail, body, fin] {
            if hollow {
                p.lineWidth = 1.3
                p.stroke()
            } else {
                p.fill()
            }
        }
        cg.setBlendMode(.clear)
        NSBezierPath(ovalIn: NSRect(x: 5.2, y: 8.0, width: 1.8, height: 1.8)).fill()
        cg.setBlendMode(.normal)
        if hollow { return }

        if mood == .thinking {
            let q = NSAttributedString(string: "?", attributes: [
                .font: NSFont.systemFont(ofSize: 8.5, weight: .heavy),
                .foregroundColor: ink,
            ])
            q.draw(at: NSPoint(x: 0.4, y: 11.4))
            return
        }

        if mood == .result {
            cg.setBlendMode(.clear)
            NSBezierPath(rect: NSRect(x: 12.0, y: 10.8, width: 5.6, height: 7.0)).fill()
            cg.setBlendMode(.normal)
            ink.setFill()
            NSBezierPath(rect: NSRect(x: 13.0, y: 11.6, width: 4.0, height: 5.6)).fill()
            cg.setBlendMode(.clear)
            NSBezierPath(rect: NSRect(x: 14.0, y: 13.0, width: 2.0, height: 0.9)).fill()
            NSBezierPath(rect: NSRect(x: 14.0, y: 14.9, width: 2.0, height: 0.9)).fill()
            cg.setBlendMode(.normal)
            return
        }

        guard [.waiting, .success, .error].contains(mood) else { return }
        if mood == .waiting && frame { return }

        let c = NSPoint(x: 14.2, y: 13.0)
        let R: CGFloat = 4.2
        cg.setBlendMode(.clear)
        NSBezierPath(ovalIn: NSRect(x: c.x - R - 1.2, y: c.y - R - 1.2, width: (R + 1.2) * 2, height: (R + 1.2) * 2)).fill()
        cg.setBlendMode(.normal)
        ink.setFill()
        NSBezierPath(ovalIn: NSRect(x: c.x - R, y: c.y - R, width: R * 2, height: R * 2)).fill()

        cg.setBlendMode(.clear)
        switch mood {
        case .waiting:
            NSBezierPath(rect: NSRect(x: c.x - 0.65, y: c.y - 0.4, width: 1.3, height: 2.6)).fill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 0.7, y: c.y - 2.0, width: 1.4, height: 1.4)).fill()
        case .success:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: c.x - 2.0, y: c.y))
            p.line(to: NSPoint(x: c.x - 0.6, y: c.y - 1.5))
            p.line(to: NSPoint(x: c.x + 2.0, y: c.y + 1.6))
            p.lineWidth = 1.3
            p.lineCapStyle = .round
            p.stroke()
        case .error:
            let p = NSBezierPath()
            p.move(to: NSPoint(x: c.x - 1.6, y: c.y - 1.6))
            p.line(to: NSPoint(x: c.x + 1.6, y: c.y + 1.6))
            p.move(to: NSPoint(x: c.x + 1.6, y: c.y - 1.6))
            p.line(to: NSPoint(x: c.x - 1.6, y: c.y + 1.6))
            p.lineWidth = 1.3
            p.lineCapStyle = .round
            p.stroke()
        default:
            break
        }
        cg.setBlendMode(.normal)
    }
}
