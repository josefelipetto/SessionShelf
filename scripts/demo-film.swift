// Renders a bilingual walkthrough from native SessionShelf demo snapshots.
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
let clicks: [CGFloat] = [3.45, 6.1, 8.9, 10.65, 14.75]

func pointer(_ t: CGFloat, _ pos: CGPoint) {
    saved {
        for click in clicks where t >= click && t < click + 0.46 {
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
let duration = 28
let frameCache = NSCache<NSURL, CGImage>()
frameCache.countLimit = 40
func shot(_ name: String, time: CGFloat) throws -> CGImage {
    let phase = Int(time * 16 / 1.15) % 16
    let url = assets.appendingPathComponent(args[2] + "/" + name + "/\(phase).png")
    if let cached = frameCache.object(forKey: url as NSURL) { return cached }
    let frame = try image(url)
    frameCache.setObject(frame, forKey: url as NSURL)
    return frame
}
base(try image(assets.appendingPathComponent("icon.png")))
let wallpaper = ctx.makeImage()!
terminal()
let withTerminal = ctx.makeImage()!
let full = CGRect(x: 0, y: 0, width: 832, height: 468)

let menuCounters = try image(assets.appendingPathComponent("menu-counters.png"))

// Two crops of the same four fictional sessions. The button, panel and shelf are native captures.
func presentationOverview(_ t: CGFloat) throws {
    draw(wallpaper, at: full)
    let left = CGRect(x: 42, y: 96, width: 365, height: 248)
    let right = CGRect(x: 425, y: 96, width: 365, height: 248)
    txt(pt ? "Barra de menus" : "Menu bar", left.minX, 65, size: 17, weight: .semibold)
    txt(pt ? "Faixa flutuante" : "Floating shelf", right.minX, 65, size: 17, weight: .semibold)
    for desktop in [left, right] {
        saved {
            ctx.addPath(round(desktop, 13)); ctx.clip()
            gradient(0xC0D7E7, 0x94AACA, from: p(desktop.minX, desktop.minY), to: p(desktop.maxX, desktop.maxY))
        }
    }
    let list = try shot("statusList", time: t)
    let popoverWidth: CGFloat = 281
    let popover = CGRect(x: 100, y: 130, width: popoverWidth,
                         height: popoverWidth * CGFloat(list.height) / CGFloat(list.width))
    saved {
        ctx.addPath(round(left, 13)); ctx.clip()
        ctx.setFillColor(cg(0xE1EBF4)); ctx.fill(CGRect(x: left.minX, y: left.minY, width: left.width, height: 28))
        draw(menuCounters, at: CGRect(x: 209, y: 98, width: 127.1, height: 24))
        txt("10:42", 390, 101, size: 13, color: 0x24344A, weight: .semibold, right: true)
        ctx.setAlpha(ramp(t, 0.45, 0.7))
        shadow(popover, 8, intensity: 0.8)
        fill(path(p(268, popover.minY)) { q in
            q.addLine(to: p(275, popover.minY - 7)); q.addLine(to: p(282, popover.minY))
        }, cg(0x202020))
        ctx.addPath(round(popover, 8)); ctx.clip()
        draw(list, at: popover)
    }
    let compact = try shot("compactMixed", time: t)
    let shelfWidth: CGFloat = 270
    let shelfHeight = shelfWidth * CGFloat(compact.height) / CGFloat(compact.width)
    let bar = CGRect(x: right.midX - shelfWidth / 2, y: right.midY - shelfHeight / 2,
                     width: shelfWidth, height: shelfHeight)
    shadow(bar, 16, intensity: 0.72)
    draw(compact, at: bar)
    txt(pt ? "Uma pergunta, uma mensagem nova, duas sessões rodando"
           : "One question, one unread message, two sessions running", 416, 372, size: 22, weight: .semibold, center: true)
    txt(pt ? "Passe o mouse sobre o ícone na barra de menus ou abra a faixa flutuante."
           : "Hover over the menu bar icon or open the floating shelf.", 416, 408, size: 15, color: 0x354862, center: true)
    let cursor = at(t, [(0, p(340, 167)), (0.42, p(280, 116)), (3.7, p(280, 116)),
                        (4.85, p(745, 285)), (5.8, p(bar.minX + 56, bar.midY + 4))])
    pointer(-1, cursor)
}

func shelf(_ name: String, time: CGFloat, at rect: CGRect = card) throws {
    shadow(rect, 17 * rect.width / card.width, intensity: 1)
    draw(try shot(name, time: time), at: rect)
}

// Crop the actual two cards and slide them into their new positions after the star click.
func favoriteSwap(_ progress: CGFloat, time: CGFloat) throws {
    try shelf("favorite", time: time)
    let from = try shot("selected", time: time)
    let to = try shot("favorite", time: time)
    let scale = CGFloat(to.width) / card.width
    let first = CGRect(x: 12, y: 42, width: 175, height: 123)
    let second = first.offsetBy(dx: 183, dy: 0)
    let track = first.union(second).offsetBy(dx: card.minX, dy: card.minY)
    ctx.setFillColor(cg(0x161821))
    ctx.fill(track)
    func tile(_ source: CGImage, from crop: CGRect, x: CGFloat) {
        guard let part = source.cropping(to: crop.applying(CGAffineTransform(scaleX: scale, y: scale))) else { return }
        draw(part, at: CGRect(x: card.minX + x, y: card.minY + first.minY, width: first.width, height: first.height))
    }
    tile(from, from: first, x: mix(first.minX, second.minX, progress))
    tile(to, from: first, x: mix(second.minX, first.minX, progress))
}

struct Caption {
    let start: CGFloat
    let title: String
    let detail: String
    init(_ start: CGFloat, _ en: (String, String), _ br: (String, String)) {
        self.start = start
        (title, detail) = pt ? br : en
    }
}
let captions = [
    Caption(0, ("Star the review to bring it to the front", "The star stays with the session as the agent works."),
                  ("A estrela traz a revisão para o início", "A sessão continua favorita enquanto o agente trabalha.")),
    Caption(5.65, ("Right-click the card", "Change its priority or edit its tags here."),
                  ("Clique com o botão direito no cartão", "Aqui você muda a prioridade ou edita as etiquetas.")),
    Caption(9.95, ("Open the review in its terminal", "Opening the session clears its unread dot."),
                  ("Abra a revisão no terminal", "Abrir a sessão limpa o indicador de mensagem não lida.")),
    Caption(13.05, ("Done with this reply? Click Close.", "The card leaves the shelf. The conversation stays open."),
                   ("Terminou a revisão? Clique em Fechar.", "O cartão sai da fila. A conversa continua aberta.")),
    Caption(16.55, ("A new reply brings the card back", "The pull request is still a favorite."),
                   ("A PR recebeu uma nova resposta", "O cartão volta ao início da fila com a estrela.")),
    Caption(19.45, ("Twelve sessions side by side", "⋯  →  Sessions per Page  →  12"),
                   ("Doze sessões lado a lado", "⋯  →  Sessões por página  →  12"))
]

// Coordinates are in the movie's 832 × 468 point canvas. The shelf starts at (42, 76).
let positions: [(CGFloat, CGPoint)] = [
    (0, p(116,188)), (1.45,p(116,188)), (2.08,p(322,173)), (2.8,p(322,173)),
    (3.32,p(393,138)), (3.52,p(393,138)), (4.15,p(210,138)), (4.95,p(210,138)),
    (5.85,p(182,166)), (6.28,p(182,166)),
    (7.1,p(269,223)), (7.65,p(269,223)), (8.65,p(474,221)), (9.05,p(474,221)),
    (9.55,p(386,277)), (9.8,p(386,277)), (10.45,p(91,324)), (10.8,p(91,324)),
    (11.5,p(484,270)), (12.45,p(484,270)), (13.0,p(310,94)),
    (13.35,p(189,174)), (13.85,p(189,272)), (14.6,p(737,324)), (15.05,p(737,324)), (15.65,p(529,273)),
    (16.5,p(529,273)), (17.3,p(198,152)), (18.55,p(198,152)), (19.35,p(744,97))
]

func drawWide(_ t: CGFloat) throws {
    // Begin at a readable card scale, then pull back to show the entire single row.
    let progress = ramp(t, 19.7, 21.15)
    let targetWidth: CGFloat = 800
    let nativeWidth: CGFloat = 1440
    let zoom = mix(1, targetWidth / nativeWidth, progress)
    let width = nativeWidth * zoom
    let height = card.height * zoom
    let rect = CGRect(x: mix(card.minX, (full.width - targetWidth) / 2, progress),
                      y: card.midY - height / 2, width: width, height: height)
    draw(try shot("wide", time: t), at: rect)
}

func frame(_ elapsed: CGFloat) throws {
    // The introduction ends on the same 1 / 1 / 2 state as the expanded shelf.
    if elapsed < 6 {
        try presentationOverview(elapsed)
        return
    }
    let t = elapsed - 4
    draw(wallpaper, at: full)
    let terminalOpacity = ramp(t, 10.65, 10.92) * (1 - ramp(t, 12.82, 13.1))
    let name: String
    switch t {
    case ..<3.45: name = "selected"
    case ..<6.1: name = "favorite"
    case ..<7.58: name = "menu"
    case ..<8.9: name = "priority"
    case ..<10.65: name = "organized"
    case ..<14.75: name = "read"
    case ..<16.75: name = "closed"
    default: name = "backlog"
    }
    if t < 19.7 {
        if t >= 3.45 && t < 3.84 {
            try favoriteSwap(ramp(t, 3.45, 3.84), time: t)
        } else {
            try shelf(name, time: t)
        }
    } else {
        try drawWide(t)
    }
    if terminalOpacity > 0 {
        let compactFrame = try shot("compact", time: t)
        let compactWidth = 36 * CGFloat(compactFrame.width) / CGFloat(compactFrame.height)
        let compact = CGRect(x: full.midX - compactWidth / 2, y: card.minY, width: compactWidth, height: 36)
        saved {
            ctx.setAlpha(terminalOpacity)
            draw(withTerminal, at: full)
            shadow(compact, 16, intensity: 0.9)
            draw(compactFrame, at: compact)
        }
    }

    let index = captions.lastIndex(where: { t >= $0.start }) ?? 0
    let caption = captions[index]
    let next = index + 1 < captions.count ? captions[index + 1].start : CGFloat(duration) + 1
    let opacity = (index == 0 ? 1 : ramp(t, caption.start, caption.start + 0.15)) * (1 - ramp(t, next - 0.12, next))
    saved {
        ctx.setAlpha(opacity)
        txt(caption.title, 416, 372, size: 24, weight: .semibold, center: true)
        txt(caption.detail, 416, 408, size: 15, color: 0x354862, center: true)
    }
    if t < 19.75 {
        saved {
            ctx.setAlpha(1 - ramp(t, 19.44, 19.74))
            pointer(t, at(t, positions))
        }
    }
}

if args[3] == "frames" {
    for n in 0..<(fps * duration) {
        try autoreleasepool {
            try frame(CGFloat(n) / CGFloat(fps))
            FileHandle.standardOutput.write(Data(bytesNoCopy: buffer, count: width * height * 4, deallocator: .none))
        }
    }
} else {
    let folder = URL(fileURLWithPath: args[3], isDirectory: true)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    for t in [0.2, 2.0, 5.7, 6.3, 7.62, 8.4, 10.8, 12.74, 13.5, 15.4, 18.65, 19.6, 21.9, 24.1, 26.7] {
        try frame(t)
        let out = folder.appendingPathComponent(args[2] + "-" + String(t) + ".png")
        let file = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(file, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(file))
    }
}
