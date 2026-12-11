// Renders a silent, 15-second walkthrough from native SessionShelf demo snapshots.
// The only simulated app window is the terminal opened by the fictional Codex session.
import AppKit
import ImageIO

let args = CommandLine.arguments
guard args.count == 4, ["en", "pt"].contains(args[2]) else {
    fputs("Usage: demo-film <assets> <en|pt> <frames|sampling-folder>\n", stderr)
    exit(64)
}
let assets = URL(fileURLWithPath: args[1], isDirectory: true)
let pt = args[2] == "pt"
let rgb = CGColorSpace(name: CGColorSpace.sRGB)!
let width = 1664, height = 936, fps = 30
let scale = CGFloat(width) / 832
let buffer = UnsafeMutableRawPointer.allocate(byteCount: width * height * 4, alignment: 64)
defer { buffer.deallocate() }
let ctx = CGContext(data: buffer, width: width, height: height, bitsPerComponent: 8,
                    bytesPerRow: width * 4, space: rgb,
                    bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue)!
ctx.translateBy(x: 0, y: CGFloat(height))
ctx.scaleBy(x: scale, y: -scale)
NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
let card = CGRect(x: 42, y: 76, width: 748, height: 278)
let compact = CGRect(x: 193, y: 76, width: 446, height: 36)
let ink = 0x182339

func cg(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255, green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}
func saved(_ body: () -> Void) { ctx.saveGState(); body(); ctx.restoreGState() }
func round(_ r: CGRect, _ radius: CGFloat) -> CGPath {
    CGPath(roundedRect: r, cornerWidth: radius, cornerHeight: radius, transform: nil)
}
func fill(_ path: CGPath, _ color: CGColor) { ctx.setFillColor(color); ctx.addPath(path); ctx.fillPath() }
func txt(_ s: String, _ x: CGFloat, _ y: CGFloat, size: CGFloat, color: Int = ink,
         weight: NSFont.Weight = .regular, mono: Bool = false, center: Bool = false, right: Bool = false) {
    let font = mono ? NSFont.monospacedSystemFont(ofSize: size, weight: weight) : NSFont.systemFont(ofSize: size, weight: weight)
    let str = NSAttributedString(string: s, attributes: [.font: font, .foregroundColor: NSColor(cgColor: cg(color))!])
    let w = str.size().width
    str.draw(at: CGPoint(x: x - (center ? w / 2 : right ? w : 0), y: y))
}
func image(_ url: URL) throws -> CGImage {
    guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
          let im = CGImageSourceCreateImageAtIndex(source, 0, nil) else { throw CocoaError(.fileReadCorruptFile) }
    return im
}
func draw(_ im: CGImage, at r: CGRect) {
    saved {
        ctx.translateBy(x: r.minX, y: r.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.interpolationQuality = .high
        ctx.draw(im, in: .init(origin: .zero, size: r.size))
    }
}
func path(_ start: CGPoint, curve: (CGMutablePath) -> Void) -> CGPath {
    let p = CGMutablePath(); p.move(to: start); curve(p); p.closeSubpath(); return p
}
func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { .init(x: x, y: y) }
func gradient(_ a: Int, _ b: Int, from: CGPoint, to: CGPoint) {
    let g = CGGradient(colorsSpace: rgb, colors: [cg(a), cg(b)] as CFArray, locations: [0,1])!
    ctx.drawLinearGradient(g, start: from, end: to, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
}
func base(_ icon: CGImage) {
    gradient(0xEFF4FD, 0xD8E7F2, from: p(225, 0), to: p(637, 469))
    // Static paper-like folds keep the moving product legible on a light desktop.
    let wave = path(p(-70, 475)) { q in
        q.addCurve(to: p(465, 245), control1: p(100, 526), control2: p(245, 461))
        q.addCurve(to: p(890, 45), control1: p(634, 80), control2: p(755, 34))
        q.addLine(to: p(890, 475))
    }
    saved { ctx.addPath(wave); ctx.clip()
        gradient(0xD0DEF1, 0xE3E5FB, from: p(100, 467), to: p(790, 65)) }
    let fold = path(p(317, 492)) { q in
        q.addCurve(to: p(895, 284), control1: p(553, 451), control2: p(609, 297))
        q.addLine(to: p(895, 492))
    }
    saved { ctx.addPath(fold); ctx.clip()
        gradient(0xD8E2F4, 0xF3E1E2, from: p(380, 443), to: p(887, 419)) }
    draw(icon, at: CGRect(x: 38, y: 14, width: 33, height: 33))
    txt("SessionShelf", 77, 20, size: 16, weight: .semibold)
    txt("macOS", 183, 23, size: 12, color: 0x52617A)
    txt(pt ? "Sessões fictícias" : "Fictional sessions", 790, 23, size: 12, color: 0x52617A, right: true)
}
func shadow(_ r: CGRect, _ radius: CGFloat, intensity: CGFloat) {
    saved {
        ctx.setShadow(offset: CGSize(width: 0, height: -4), blur: 12 * scale,
                      color: cg(0x1D3154, 0.28 * intensity))
        fill(round(r.insetBy(dx: 1, dy: 1), radius), cg(0x14161E, intensity))
    }
}
func terminal() {
    let r = CGRect(x: 113, y: 143, width: 606, height: 189)
    shadow(r, 12, intensity: 0.82)
    fill(round(r, 12), cg(0x192032))
    saved {
        ctx.addPath(round(r, 12)); ctx.clip()
        ctx.setFillColor(cg(0x2B3447)); ctx.fill(CGRect(x: r.minX, y: r.minY, width: r.width, height: 30))
    }
    for (index, col) in [0xFD736A, 0xF5C457, 0x63CE8B].enumerated() {
        ctx.setFillColor(cg(col)); ctx.fillEllipse(in: CGRect(x: 125 + index * 14, y: 154, width: 8, height: 8))
    }
    txt("checkout — codex", 416, 150, size: 12, color: 0xE3E8F3, weight: .medium, center: true)
    txt("›", 134, 190, size: 16, color: 0x9AAFFF, weight: .semibold, mono: true)
    txt(pt ? "Revise a PR #482 do checkout." : "Review PR #482 for checkout regressions.",
        154, 191, size: 14, color: 0xDDE6F8, mono: true)
    txt("●", 136, 229, size: 10, color: 0x7FCFC7)
    txt(pt ? "Uma nova tentativa pode cobrar o mesmo pedido duas vezes." : "A retry can charge the same order twice.",
        154, 224, size: 13.4, color: 0xF1F5FB, mono: true)
    txt(pt ? "Adicione uma chave de idempotência." : "Add an idempotency key.",
        154, 245, size: 13.4, color: 0xF1F5FB, mono: true)
    txt("›", 134, 282, size: 16, color: 0x9AAFFF, weight: .semibold, mono: true)
}

func ease(_ v: CGFloat) -> CGFloat { let x = max(0, min(1, v)); return x*x*(3-2*x) }
func ramp(_ t: CGFloat, _ a: CGFloat, _ b: CGFloat) -> CGFloat { ease((t-a)/(b-a)) }
func mix(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat { a + (b - a)*x }
func at(_ t: CGFloat, _ path: [(CGFloat, CGPoint)]) -> CGPoint {
    guard let first = path.first, let last = path.last else { return .zero }
    if t <= first.0 { return first.1 }
    for (left, right) in zip(path, path.dropFirst()) where t <= right.0 {
        let u = ramp(t, left.0, right.0)
        return p(mix(left.1.x, right.1.x, u), mix(left.1.y, right.1.y, u))
    }
    return last.1
}
func pointer(_ t: CGFloat, _ pos: CGPoint) {
    saved {
        for click in [CGFloat(5.0), 12.20] where t >= click && t < click + 0.46 {
            let f = (t-click)/0.46, radius = 5 + 21*ease(f)
            ctx.setStrokeColor(cg(0xC4CFFF, 0.88*(1-f)))
            ctx.setLineWidth(1.8*(1-f)+0.4)
            ctx.strokeEllipse(in: CGRect(x: pos.x-radius, y: pos.y-radius, width: 2*radius, height: 2*radius))
        }
        ctx.translateBy(x: pos.x, y: pos.y)
        let arrow = path(p(0, 0)) { a in
            for q in [p(1, 19), p(5.7, 14.5), p(9.6, 22), p(13, 20.4), p(9.25, 13.2), p(15.8, 12.2)] { a.addLine(to: q) }
        }
        ctx.setShadow(offset: CGSize(width: 0, height: -1), blur: 2, color: cg(0x08101E, 0.6))
        ctx.setLineJoin(.round); ctx.setLineWidth(1.35)
        ctx.setFillColor(cg(0x1E2635)); ctx.setStrokeColor(cg(0xFFFFFF))
        ctx.addPath(arrow); ctx.drawPath(using: .fillStroke)
    }
}
let shots = try Dictionary(uniqueKeysWithValues: ["working", "ready", "selected", "compact", "resolved"].map {
    ($0, try image(assets.appendingPathComponent(args[2] + "/" + $0 + ".png")))
})
// Animate the actual SwiftUI progress marks in the still captures using their native period.
struct Mark { let center: CGPoint; let crop: CGImage }
let marks: [String: [Mark]] = Dictionary(uniqueKeysWithValues: shots.map { key, shot in
    let small = key == "compact"
    let area = small ? compact : card
    let factor = CGFloat(shot.width) / area.width
    let head: CGFloat = small ? (pt ? 149.5 : 134.5) : (pt ? (["ready", "selected"].contains(key) ? 153.5 : 146.5) : 138.5)
    let body: [CGFloat] = small ? [] : key == "resolved" ? [271,515] : key == "working" ? [210,393,576] : [393,576]
    let coords = [p(head, small ? 18 : 21)] + body.map { p($0,59) }
    return (key, coords.compactMap { pos -> Mark? in
        let rect = CGRect(x: (pos.x-7)*factor, y: (pos.y-7)*factor, width: 14*factor, height: 14*factor)
        return shot.cropping(to: rect).map { Mark(center: pos, crop: $0) }
    })
})
func shelf(_ key: String, _ rect: CGRect, _ time: CGFloat) {
    let original = key == "compact" ? compact : card
    saved {
        ctx.translateBy(x: rect.minX, y: rect.minY)
        ctx.scaleBy(x: rect.width/original.width, y: rect.height/original.height)
        draw(shots[key]!, at: CGRect(origin: .zero, size: original.size))
        for mark in marks[key] ?? [] {
            saved {
                ctx.translateBy(x: mark.center.x, y: mark.center.y)
                let tile = CGRect(x: -7, y: -7, width: 14, height: 14)
                ctx.addEllipse(in: tile); ctx.clip()
                ctx.rotate(by: time * 2 * .pi / 1.15)
                draw(mark.crop, at: tile)
            }
        }
    }
}
base(try image(assets.appendingPathComponent("icon.png")))
let wallpaper = ctx.makeImage()!
terminal()
let withTerminal = ctx.makeImage()!
let full = CGRect(x: 0, y: 0, width: 832, height: 468)
let positions: [(CGFloat, CGPoint)] = [
    (0,p(167,176)),(2.36,p(167,176)),(3.15,p(315,170)),(4.60,p(315,170)),(4.92,p(329,166)),
    (5.30,p(329,166)),(6.04,p(481,273)),(7.98,p(481,273)),(8.87,p(308,95)),
    (9.18,p(308,95)),(9.83,p(331,171)),(10.65,p(331,171)),(11.15,p(333,294)),
    (11.97,p(699,324)),(12.55,p(699,324)),(13.18,p(552,277)),(14.35,p(552,277))
]
let starts: [CGFloat] = [0, 2.52, 5.25, 9.0, 12.52]
let captions = pt ? ["O Claude está esperando sua resposta.", "O Codex terminou de revisar a PR #482.",
                     "Um clique abre a revisão no terminal.", "A revisão fica na fila até você clicar em Resolver.",
                     "Revisão resolvida. Falta uma resposta."]
    : ["Claude is waiting for your answer.", "Codex finished reviewing PR #482.",
       "One click opens the review in Terminal.", "The review stays pending until you click Resolve.",
       "One review cleared. One reply to go."]

func frame(_ t: CGFloat) {
    let term = ramp(t, 5.07, 5.38) * (1-ramp(t, 9.0, 9.31))
    draw(wallpaper, at: full)
    if term > 0 {
        saved {
            ctx.setAlpha(term)
            draw(withTerminal, at: full)
            if Int(t*1.75) % 2 == 0 {
                ctx.setFillColor(cg(0xB7C6DE)); ctx.fill(CGRect(x: 154, y: 286, width: 7, height: 15))
            }
        }
    }
    let pos = at(t, positions)
    var key = "working"
    if t >= 2.45 { key = "ready" }
    if (pos.x >= 237 && t >= 2.45 && t < 9.0) || t > 9.45 { key = "selected" }
    if t >= 12.30 { key = "resolved" }
    if term < 1 {
        saved {
            ctx.setAlpha(1-term)
            let rect = card.insetBy(dx: 38*term, dy: 11*term).offsetBy(dx: 0, dy: -21*term)
            shadow(rect, 19, intensity: 1)
            shelf(key, rect, t)
        }
    }
    if term > 0 {
        saved {
            ctx.setAlpha(term)
            shadow(compact, 16, intensity: 0.9)
            shelf("compact", compact, t)
        }
    }

    let index = starts.lastIndex(where: { t >= $0 }) ?? 0
    let next = index + 1 < starts.count ? starts[index + 1] : 99
    let opacity = (index == 0 ? 1 : ramp(t, starts[index], starts[index]+0.14)) * (1-ramp(t, next-0.12, next))
    saved { ctx.setAlpha(opacity)
        txt(captions[index], 416, 384 + 3*(1-opacity), size: 25.5, weight: .semibold, center: true) }
    let bar: CGFloat = 21, gap: CGFloat = 4
    for i in starts.indices {
        let rect = CGRect(x: 416-(bar*5+gap*4)/2+CGFloat(i)*(bar+gap), y: 436, width: bar, height: 2.5)
        fill(round(rect, 1.25), cg(i == index ? 0x465D8D : 0x8C9DB7, i == index ? 1 : 0.5))
    }
    pointer(t, pos)
}

if args[3] == "frames" {
    for n in 0..<(fps * 15) {
        autoreleasepool {
            frame(CGFloat(n)/CGFloat(fps))
            FileHandle.standardOutput.write(Data(bytesNoCopy: buffer, count: width*height*4, deallocator: .none))
        }
    }
} else {
    let folder = URL(fileURLWithPath: args[3], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for t in [0.0, 3.5, 6.4, 9.93, 12.06, 13.8] {
        frame(t)
        let out = folder.appendingPathComponent(args[2] + "-" + String(t) + ".png")
        let file = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(file, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(file))
    }
}
