import AppKit

/// 菜单栏单色小鱼状态图标（19×19 pt，模板图，自动跟随菜单栏黑白切换）
/// 方案 C：始终只有一条完整小鱼作为唯一主体，不加角标/圆徽章，靠姿态、眼神、尾巴和贴身小细节区分状态。
/// 干活中：身后两条速度线两帧错位；思考中：半闭眼 + 两颗上冒气泡两帧；整理中：嘴下叼小纸页；
/// 等你确认：放大眼 + 尾巴上翘；完成：笑眼 + 整鱼轻仰；出错：平线眼 + 汗滴 + 尾巴下垂；
/// 空闲：小鱼本体；连接中：前倾 + 尾巴左右摆两帧；离线：空心描边小鱼。
enum MenuBarIcon {
    private static var cache: [String: NSImage] = [:]
    private static let iconSize: CGFloat = 19

    private enum EyeStyle {
        case open(CGFloat)
        case thinking
        case line
        case happy
        case offline
    }

    static func image(_ mood: Mood, frame: Bool) -> NSImage {
        let key = "\(mood.rawValue)|\(frame)"
        if let cached = cache[key] { return cached }
        let img = NSImage(size: NSSize(width: iconSize, height: iconSize), flipped: false) { _ in
            draw(mood, frame: frame)
            return true
        }
        img.isTemplate = true
        cache[key] = img
        return img
    }

    // MARK: - 路径（24×24 网格，严格对应 assets/design/menubar-icons-mock.html）

    private static let fishCore = parse("M3.1 12.3 C3.1 10.9 4.1 9.6 5.7 8.7 C7.3 7.7 9.2 7.3 11.0 7.5 C11.4 6.2 12.2 5.2 13.2 4.9 C13.7 4.75 14.1 5.05 13.9 5.5 C13.55 6.3 13.3 7.0 13.5 7.9 C14.0 8.9 14.2 10.1 14.1 11.2 C13.9 12.0 13.9 12.8 14.0 13.5 C12.9 16.0 11.2 17.2 8.9 17.2 C6.4 17.2 4.3 16.1 3.5 14.2 C3.2 13.6 3.1 12.9 3.1 12.3 Z")
    private static let fishTail = parse("M13.2 11.0 C15.1 9.9 17.0 8.5 19.2 7.7 C18.6 9.2 18.0 10.9 16.4 12.1 C17.8 13.1 18.5 14.8 19.0 16.9 C16.8 15.8 15.0 14.4 13.2 13.6 Z")
    private static let fishFull = parse("M3.1 12.3 C3.1 10.9 4.1 9.6 5.7 8.7 C7.3 7.7 9.2 7.3 11.0 7.5 C11.4 6.2 12.2 5.2 13.2 4.9 C13.7 4.75 14.1 5.05 13.9 5.5 C13.55 6.3 13.3 7.0 13.5 7.9 C14.0 8.9 14.2 10.1 14.1 11.2 C15.4 10.0 17.1 8.5 19.2 7.7 C18.6 9.2 18.0 10.9 16.4 12.1 C17.8 13.1 18.5 14.8 19.0 16.9 C17.0 15.9 15.4 14.5 14.0 13.5 C12.9 16.0 11.2 17.2 8.9 17.2 C6.4 17.2 4.3 16.1 3.5 14.2 C3.2 13.6 3.1 12.9 3.1 12.3 Z")
    private static let happyEye = parse("M5.4 11.5 Q7 9.4 8.6 11.5")
    private static let flatEye = parse("M5.6 11.3 H8.4")
    private static let paperLine = parse("M-0.95 0.4 H0.95")
    private static let sweatDrop = parse("M5.1 5.5 C4.1 6.7 4.0 7.6 4.5 8.2 C5.0 8.7 5.9 8.5 6.1 7.7 C6.3 7.0 5.9 6.2 5.1 5.5 Z")
    private static let sweatHighlight = parse("M4.4 7.4 C4.5 7.8 4.8 8.0 5.1 8.0")

    // MARK: - 绘制入口

    static func draw(_ mood: Mood, frame: Bool) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        ctx.saveGState()
        // 把 SVG 的 24×24（y 向下）网格映射到 19×19（y 向上）图标坐标
        let s = iconSize / 24
        ctx.translateBy(x: 0, y: iconSize)
        ctx.scaleBy(x: s, y: -s)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.setStrokeColor(NSColor.black.cgColor)

        switch mood {
        case .idle:
            drawFish(ctx, tx: 1.5, ty: 2.0, scale: 0.9, eye: .open(1.55))
        case .working:
            drawFish(ctx, tx: -0.8, ty: 2.0, scale: 0.9, eye: .open(1.55))
            let lines = CGMutablePath()
            if frame {
                lines.move(to: CGPoint(x: 18.0, y: 9.4)); lines.addLine(to: CGPoint(x: 21.4, y: 9.4))
                lines.move(to: CGPoint(x: 18.0, y: 14.6)); lines.addLine(to: CGPoint(x: 20.6, y: 14.6))
            } else {
                lines.move(to: CGPoint(x: 19.4, y: 9.4)); lines.addLine(to: CGPoint(x: 22.8, y: 9.4))
                lines.move(to: CGPoint(x: 19.4, y: 14.6)); lines.addLine(to: CGPoint(x: 22.0, y: 14.6))
            }
            stroke(ctx, lines, width: 1.9)
        case .thinking:
            drawFish(ctx, tx: 1.2, ty: 2.0, scale: 0.9, eye: .thinking)
            let shift: CGFloat = frame ? -0.8 : 0
            fill(ctx, CGPath(ellipseIn: CGRect(x: 14.8 - 0.95, y: 4.6 + shift - 0.95, width: 1.9, height: 1.9), transform: nil))
            fill(ctx, CGPath(ellipseIn: CGRect(x: 17.2 - 1.4, y: 3.0 + shift - 1.4, width: 2.8, height: 2.8), transform: nil))
        case .result:
            drawFish(ctx, tx: 1.5, ty: 1.4, scale: 0.9, eye: .open(1.55))
            ctx.saveGState()
            ctx.translateBy(x: 3.9, y: 16.4)
            ctx.rotate(by: -12 * .pi / 180)
            let halo = CGPath(roundedRect: CGRect(x: -3.0, y: -3.5, width: 6.0, height: 7.0), cornerWidth: 1.6, cornerHeight: 1.6, transform: nil)
            clearFill(ctx, halo)
            let paper = CGPath(roundedRect: CGRect(x: -1.9, y: -2.4, width: 3.8, height: 4.8), cornerWidth: 0.7, cornerHeight: 0.7, transform: nil)
            fill(ctx, paper)
            clearStroke(ctx, paperLine, width: 0.85)
            ctx.restoreGState()
        case .waiting:
            drawFish(ctx, tx: 1.4, ty: 2.0, scale: 0.9, tailDeg: -14, eye: .open(1.8))
        case .success:
            drawFish(ctx, tx: 1.5, ty: 2.0, scale: 0.9, rotateDeg: -6, tailDeg: -8, eye: .happy)
        case .error:
            drawFish(ctx, tx: 2.0, ty: 2.7, scale: 0.86, tailDeg: 12, eye: .line)
            fill(ctx, sweatDrop)
            clearStroke(ctx, sweatHighlight, width: 0.7)
        case .connecting:
            drawFish(ctx, tx: 1.5, ty: 2.0, scale: 0.9, rotateDeg: -4, tailDeg: frame ? 10 : -10, eye: .open(1.55))
        case .offline:
            drawOffline(ctx)
        }
        ctx.restoreGState()
    }

    // MARK: - 小鱼与细节

    private static func drawFish(_ ctx: CGContext, tx: CGFloat, ty: CGFloat, scale: CGFloat,
                                 rotateDeg: CGFloat = 0, tailDeg: CGFloat = 0, eye: EyeStyle) {
        ctx.saveGState()
        ctx.translateBy(x: tx, y: ty)
        ctx.scaleBy(x: scale, y: scale)
        if rotateDeg != 0 { rotate(ctx, pivot: CGPoint(x: 11, y: 12), deg: rotateDeg) }
        fill(ctx, fishCore)
        ctx.saveGState()
        if tailDeg != 0 { rotate(ctx, pivot: CGPoint(x: 14, y: 12.8), deg: tailDeg) }
        fill(ctx, fishTail)
        ctx.restoreGState()

        switch eye {
        case .open(let r):
            clearFill(ctx, CGPath(ellipseIn: CGRect(x: 7.0 - r, y: 11.3 - r, width: r * 2, height: r * 2), transform: nil))
        case .thinking:
            let rx: CGFloat = 1.55, ry: CGFloat = 0.85
            clearFill(ctx, CGPath(ellipseIn: CGRect(x: 7.0 - rx, y: 10.5 - ry, width: rx * 2, height: ry * 2), transform: nil))
        case .line:
            clearStroke(ctx, flatEye, width: 1.5)
        case .happy:
            clearStroke(ctx, happyEye, width: 1.6)
        case .offline:
            fill(ctx, CGPath(ellipseIn: CGRect(x: 7.0 - 1.3, y: 11.3 - 1.3, width: 2.6, height: 2.6), transform: nil))
        }
        ctx.restoreGState()
    }

    private static func drawOffline(_ ctx: CGContext) {
        ctx.saveGState()
        ctx.translateBy(x: 1.5, y: 2.0)
        ctx.scaleBy(x: 0.9, y: 0.9)
        ctx.addPath(fishFull)
        ctx.setLineWidth(1.7)
        ctx.setLineJoin(.round)
        ctx.setLineCap(.round)
        ctx.strokePath()
        fill(ctx, CGPath(ellipseIn: CGRect(x: 7.0 - 1.3, y: 11.3 - 1.3, width: 2.6, height: 2.6), transform: nil))
        ctx.restoreGState()
    }

    private static func rotate(_ ctx: CGContext, pivot: CGPoint, deg: CGFloat) {
        ctx.translateBy(x: pivot.x, y: pivot.y)
        ctx.rotate(by: deg * .pi / 180)
        ctx.translateBy(x: -pivot.x, y: -pivot.y)
    }

    private static func fill(_ ctx: CGContext, _ path: CGPath) {
        ctx.addPath(path)
        ctx.fillPath()
    }

    private static func stroke(_ ctx: CGContext, _ path: CGPath, width: CGFloat) {
        ctx.saveGState()
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func clearFill(_ ctx: CGContext, _ path: CGPath) {
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.addPath(path)
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func clearStroke(_ ctx: CGContext, _ path: CGPath, width: CGFloat) {
        ctx.saveGState()
        ctx.setBlendMode(.clear)
        ctx.addPath(path)
        ctx.setLineWidth(width)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)
        ctx.strokePath()
        ctx.restoreGState()
    }

    // MARK: - 极简 SVG path 解析（只支持 M/L/Q/C/Z）

    private static func parse(_ d: String) -> CGPath {
        let path = CGMutablePath()
        let chars = Array(d)
        var i = 0
        func skipSeparators() {
            while i < chars.count, chars[i] == " " || chars[i] == "," || chars[i] == "\n" || chars[i] == "\t" { i += 1 }
        }
        func number() -> CGFloat {
            skipSeparators()
            var s = ""
            if i < chars.count, chars[i] == "-" || chars[i] == "+" { s.append(chars[i]); i += 1 }
            var dotSeen = false
            while i < chars.count {
                let c = chars[i]
                if c.isNumber { s.append(c); i += 1 }
                else if c == "." && !dotSeen { dotSeen = true; s.append(c); i += 1 }
                else { break }
            }
            return CGFloat(Double(s) ?? 0)
        }
        var current = CGPoint.zero
        var start = CGPoint.zero
        var cmd: Character = " "
        while true {
            skipSeparators()
            if i >= chars.count { break }
            let c = chars[i]
            if c.isLetter { cmd = c; i += 1 }
            switch cmd {
            case "M":
                let x = number(), y = number()
                current = CGPoint(x: x, y: y); start = current
                path.move(to: current)
                cmd = "L"
            case "L":
                let x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addLine(to: current)
            case "H":
                let x = number()
                current = CGPoint(x: x, y: current.y)
                path.addLine(to: current)
            case "V":
                let y = number()
                current = CGPoint(x: current.x, y: y)
                path.addLine(to: current)
            case "Q":
                let cx = number(), cy = number(), x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addQuadCurve(to: current, control: CGPoint(x: cx, y: cy))
            case "C":
                let c1x = number(), c1y = number(), c2x = number(), c2y = number(), x = number(), y = number()
                current = CGPoint(x: x, y: y)
                path.addCurve(to: current, control1: CGPoint(x: c1x, y: c1y), control2: CGPoint(x: c2x, y: c2y))
            case "Z", "z":
                path.closeSubpath()
                current = start
            default:
                i += 1
            }
        }
        return path
    }
}
