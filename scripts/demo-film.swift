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
func pointer(_ t: CGFloat, _ pos: CGPoint, clicks: [CGFloat]) {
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
let duration = 32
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

// Before the PR is ready the zero blue count is hidden. Reuse the app's actual
// light-menu-bar artwork for the stacked windows, reply count and running arc.
func progressCounters(at center: CGPoint) {
    let ratio = CGFloat(menuCounters.width) / 233
    let x = center.x - 46, y = center.y - 11
    for (start, width, offset) in [(0, 114, 0), (166, 30, 59)] {
        let slice = CGRect(x: CGFloat(start)*ratio, y: 0, width: CGFloat(width)*ratio,
                           height: CGFloat(menuCounters.height))
        if let part = menuCounters.cropping(to: slice) {
            draw(part, at: CGRect(x: x + CGFloat(offset), y: y, width: CGFloat(width)/2, height: 22))
        }
    }
    txt("3", x + 74.5, y + 3.5, size: 12, color: 0x00635E, weight: .medium)
}

func popover(_ image: CGImage, top: CGPoint, width: CGFloat, opacity: CGFloat = 1) {
    let rect = CGRect(x: top.x - width/2, y: top.y, width: width,
                      height: width * CGFloat(image.height) / CGFloat(image.width))
    saved {
        ctx.setAlpha(opacity)
        shadow(rect, 11, intensity: 0.85)
        fill(path(p(top.x-9, top.y+1)) { q in
            q.addLine(to: p(top.x, top.y-8)); q.addLine(to: p(top.x+9, top.y+1))
        }, cg(0x202020))
        ctx.addPath(round(rect, 11)); ctx.clip()
        draw(image, at: rect)
    }
}

func desktop(_ rect: CGRect) {
    saved {
        ctx.addPath(round(rect, 14)); ctx.clip()
        gradient(0xBCD3EB, 0x7293C2, from: p(rect.minX, rect.minY), to: p(rect.maxX, rect.maxY))
        let hill = path(p(rect.minX, rect.maxY-28)) { q in
            q.addCurve(to: p(rect.maxX, rect.minY+65), control1: p(rect.midX, rect.maxY-96),
                       control2: p(rect.midX, rect.minY+74))
            q.addLine(to: p(rect.maxX, rect.maxY)); q.addLine(to: p(rect.minX, rect.maxY))
        }
        fill(hill, cg(0xDBE7FF, 0.28))
    }
}

// Show a real alert with the cursor away from the icon. The cursor comes back
// only after the preview is visible, to open the full list without reading the PR.
func favoriteWalkthrough(_ t: CGFloat) throws {
    let screen = CGRect(x: 42, y: 57, width: 748, height: 301)
    let ready = t >= 5.5
    let zoom = ramp(t, 4.9, 5.7)
    let barHeight = mix(31, 40, zoom)
    let barCenter = p(screen.midX, screen.minY + barHeight/2)
    let top = screen.minY + barHeight + 8
    desktop(screen)
    saved {
        ctx.addPath(round(screen, 14)); ctx.clip()
        ctx.setFillColor(cg(0xE1EBF4)); ctx.fill(CGRect(x: screen.minX, y: screen.minY, width: screen.width, height: barHeight))
        let mode = pt ? "Somente na barra de menus" : "Menu Bar Only"
        txt(mode, screen.minX+17, barCenter.y-8, size: 13, color: 0x354862, weight: .medium)
        txt("10:42", screen.maxX-16, barCenter.y-8, size: 13, color: 0x24344A, weight: .semibold, right: true)
        let factor = 1 + 0.35 * zoom
        ctx.translateBy(x: barCenter.x, y: barCenter.y)
        ctx.scaleBy(x: factor, y: factor)
        let chipWidth: CGFloat = ready ? 121 : 94
        fill(round(CGRect(x: -chipWidth/2, y: -12, width: chipWidth, height: 24), 6), cg(0x263351, 0.09))
        if ready {
            draw(menuCounters, at: CGRect(x: -58.25, y: -11, width: 116.5, height: 22))
        } else {
            progressCounters(at: .zero)
        }
    }
    if t < 5 {
        let state = t < 1.35 ? "menuWorking" : t < 3.55 ? "menuStar" : "menuStarred"
        let opacity = 1 - ramp(t, 4.73, 5)
        popover(try shot(state, time: t), top: p(416, top - 6*(1-opacity)), width: 350, opacity: opacity)
    } else if ready {
        let appear = ramp(t, 5.5, 5.78)
        popover(try shot("favoriteAlert", time: t), top: p(416, top - 8*(1-appear)), width: 474, opacity: appear)
    }
    let cursor = at(t, [(0,p(540,292)), (1.1,p(383,215)), (1.5,p(383,215)),
                        (2.35,p(552,245)), (3.65,p(552,245)), (4.65,p(698,310)),
                        (8.65,p(698,310)), (9.74,p(414,315)), (10.1,p(414,315))])
    pointer(t, cursor, clicks: [1.35, 3.55, 9.98])
}

// Two presentation modes, with the same PR still unread in both.
func presentationOverview(_ t: CGFloat) throws {
    let left = CGRect(x: 42, y: 96, width: 365, height: 248)
    let right = CGRect(x: 425, y: 96, width: 365, height: 248)
    txt(pt ? "Barra de menus" : "Menu bar", left.minX, 65, size: 17, weight: .semibold)
    txt(pt ? "Faixa flutuante" : "Floating shelf", right.minX, 65, size: 17, weight: .semibold)
    desktop(left)
    desktop(right)
    saved {
        ctx.addPath(round(left, 13)); ctx.clip()
        ctx.setFillColor(cg(0xE1EBF4)); ctx.fill(CGRect(x: left.minX, y: left.minY, width: left.width, height: 28))
        draw(menuCounters, at: CGRect(x: 177, y: 98, width: 127.1, height: 24))
        txt("10:42", 390, 101, size: 13, color: 0x24344A, weight: .semibold, right: true)
    }
    popover(try shot("menuUnread", time: t), top: p(240, 131), width: 281)
    let compact = try shot("compactMixed", time: t)
    let shelfWidth: CGFloat = 270
    let shelfHeight = shelfWidth * CGFloat(compact.height) / CGFloat(compact.width)
    let bar = CGRect(x: right.midX - shelfWidth / 2, y: right.midY - shelfHeight / 2,
                     width: shelfWidth, height: shelfHeight)
    shadow(bar, 16, intensity: 0.72)
    draw(compact, at: bar)
    let cursor = at(t, [(10.1, p(292, 293)), (10.94,p(173,199)), (12,p(173,199)),
                        (12.8,p(603,230)), (13.65,p(bar.minX+59, bar.midY+4))])
    pointer(t, cursor, clicks: [13.94])
}

func shelf(_ name: String, time: CGFloat, at rect: CGRect = card) throws {
    shadow(rect, 17 * rect.width / card.width, intensity: 1)
    draw(try shot(name, time: time), at: rect)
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
    Caption(0, ("Star the session while Codex reviews your PR", "Right-click the session and choose Add to favorites."),
               ("Favorite a sessão durante a revisão da PR", "Clique com o botão direito na sessão e escolha Adicionar aos favoritos.")),
    Caption(5.22, ("A new message from a favorite", "The alert appears even when Codex doesn’t need a reply."),
                  ("Nova mensagem de uma sessão favorita", "O aviso aparece mesmo quando o Codex não pede uma resposta.")),
    Caption(10.1, ("The message stays unread", "Look for the blue dot in the menu bar or on the floating shelf."),
                  ("A mensagem continua não lida", "O ponto azul aparece na barra de menus ou na faixa flutuante.")),
    Caption(14.1, ("Right-click a card to set its priority", "Your favorite stays at the front of the shelf."),
                  ("Clique com o botão direito para definir a prioridade", "A sessão favorita continua no início da fila.")),
    Caption(18.95, ("Open the review in its terminal", "Opening the session clears the blue dot."),
                   ("Abra a revisão no terminal", "Ao abrir a sessão, o ponto azul desaparece.")),
    Caption(22.05, ("Done with this review? Click Close.", "The card leaves the shelf. The conversation stays open."),
                   ("Terminou a revisão? Clique em Fechar.", "O cartão sai da fila. A conversa continua aberta.")),
    Caption(25.55, ("A new reply brings the card back", "The pull request is still a favorite."),
                   ("A PR recebeu uma nova resposta", "O cartão volta ao início da fila com a estrela.")),
    Caption(28.45, ("Twelve sessions side by side", "⋯  →  Sessions per Page  →  12"),
                   ("Doze sessões lado a lado", "⋯  →  Sessões por página  →  12"))
]

// Coordinates are in the movie's 832 × 468 point canvas. The shelf starts at (42, 76).
let positions: [(CGFloat, CGPoint)] = [
    (5.1,p(210,138)),
    (5.85,p(182,166)), (6.28,p(182,166)),
    (7.1,p(269,242)), (7.65,p(269,242)), (8.65,p(474,221)), (9.05,p(474,221)),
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

func shelfWalkthrough(_ t: CGFloat) throws {
    let terminalOpacity = ramp(t, 10.65, 10.92) * (1 - ramp(t, 12.82, 13.1))
    let name: String
    switch t {
    case ..<6.1: name = "favorite"
    case ..<7.58: name = "menu"
    case ..<8.9: name = "priority"
    case ..<10.65: name = "organized"
    case ..<14.75: name = "read"
    case ..<16.75: name = "closed"
    default: name = "backlog"
    }
    if t < 19.7 {
        try shelf(name, time: t)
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

    if t < 19.75 {
        saved {
            ctx.setAlpha(1 - ramp(t, 19.44, 19.74))
            pointer(t, at(t, positions), clicks: [6.1, 8.9, 10.65, 14.75])
        }
    }
}

func frame(_ t: CGFloat) throws {
    draw(wallpaper, at: full)
    if t < 10.1 {
        try favoriteWalkthrough(t)
    } else if t < 14.1 {
        try presentationOverview(t)
    } else {
        try shelfWalkthrough(t - 9)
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
    for t in [0.3, 2.7, 4.3, 5.3, 6.6, 9.8, 11.4, 13.8, 14.9, 16.0, 17.6, 18.5, 20.4, 22.6, 24.5, 26.7, 30.8] {
        try frame(t)
        let out = folder.appendingPathComponent(args[2] + "-" + String(t) + ".png")
        let file = CGImageDestinationCreateWithURL(out as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(file, ctx.makeImage()!, nil)
        precondition(CGImageDestinationFinalize(file))
    }
}
