import AppKit

// Run with: swift scripts/icon.swift build/SessionShelf.iconset
guard CommandLine.arguments.count == 2 else {
    FileHandle.standardError.write(Data("Usage: swift scripts/icon.swift <output.iconset>\n".utf8))
    exit(64)
}
let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)

func color(_ hex: Int, _ alpha: CGFloat = 1) -> CGColor {
    CGColor(srgbRed: CGFloat((hex >> 16) & 255) / 255,
            green: CGFloat((hex >> 8) & 255) / 255,
            blue: CGFloat(hex & 255) / 255, alpha: alpha)
}

func draw(_ ctx: CGContext, pixels: Int) {
    let scale = CGFloat(pixels) / 1024
    let small = pixels <= 32
    ctx.scaleBy(x: scale, y: scale)
    let rgb = CGColorSpace(name: CGColorSpace.sRGB)!

    func rounded(_ rect: CGRect, radius: CGFloat, top: Int, bottom: Int,
                 rim: CGFloat = 0, shadow: CGFloat = 0) {
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        if shadow > 0 {
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: -shadow * scale * 0.5),
                          blur: shadow * scale, color: color(0x05091F, 0.5))
            ctx.setFillColor(color(bottom))
            ctx.addPath(path)
            ctx.fillPath()
            ctx.restoreGState()
        }
        ctx.saveGState()
        ctx.addPath(path)
        ctx.clip()
        let gradient = CGGradient(colorsSpace: rgb, colors: [color(top), color(bottom)] as CFArray,
                                  locations: [0, 1])!
        ctx.drawLinearGradient(gradient, start: CGPoint(x: rect.midX, y: rect.maxY),
                               end: CGPoint(x: rect.midX, y: rect.minY), options: [])
        if rim > 0 && !small {
            ctx.setStrokeColor(color(0xFFFFFF, rim))
            ctx.setLineWidth(7)
            ctx.addPath(path)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    // Artwork uses a bottom-left origin and the standard macOS icon inset.
    rounded(CGRect(x: 100, y: 100, width: 824, height: 824),
            radius: 185, top: 0x353E76, bottom: 0x10152F, rim: 0.18, shadow: 26)
    let backHeight: CGFloat = small ? 277 : 291
    for left in [true, false] {
        ctx.saveGState()
        ctx.translateBy(x: left ? 368 : 656, y: 377)
        ctx.rotate(by: (left ? 1 : -1) * .pi / 22)
        rounded(CGRect(x: -93, y: 0, width: 186, height: backHeight),
                radius: 40, top: left ? 0x8EDCFF : 0xC4ACFF,
                bottom: left ? 0x4286F0 : 0x7661EF, rim: 0.42, shadow: 16)
        ctx.restoreGState()
    }
    // At 16 and 32 px, snap the card and shelf edges to the pixel grid.
    let front = small ? CGRect(x: 384, y: 384, width: 256, height: 384)
                      : CGRect(x: 395, y: 375, width: 234, height: 362)
    rounded(front,
            radius: 48, top: 0xFFFFFF, bottom: 0xD5DEFF, rim: 0.65, shadow: 25)
    if !small {
        for (index, width) in [146, 103].enumerated() {
            let line = CGRect(x: 439, y: 584 - 50 * index, width: width, height: 23)
            rounded(line, radius: 11.5, top: 0x6875AB, bottom: 0x6875AB)
        }
    }
    let shelf = small ? CGRect(x: 192, y: 256, width: 640, height: 64)
                      : CGRect(x: 214, y: 264, width: 596, height: 64)
    rounded(shelf, radius: shelf.height / 2, top: 0xFFFFFF, bottom: 0xB9C7F3,
            rim: 0.65, shadow: 16)
    let diameter: CGFloat = small ? 148 : 126
    let dot = CGRect(x: 633 - diameter / 2, y: 721 - diameter / 2, width: diameter, height: diameter)
    let border = small ? 24.0 : 17.0
    ctx.setFillColor(color(0x2C3566))
    ctx.fillEllipse(in: dot.insetBy(dx: -border, dy: -border))
    rounded(dot, radius: diameter / 2, top: 0xFFDA78, bottom: 0xFF932A, rim: 0.55)
}

// iconutil needs a separate file per point size and backing scale, even where
// two representations have the same number of pixels.
for size in [16, 32, 128, 256, 512] {
    for factor in [1, 2] {
        let pixels = size * factor
        guard let context = CGContext(data: nil, width: pixels, height: pixels, bitsPerComponent: 8,
                                       bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                       bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { fatalError("Could not allocate \(pixels)px bitmap") }
        draw(context, pixels: pixels)
        let image = NSBitmapImageRep(cgImage: context.makeImage()!)
        image.size = NSSize(width: size, height: size)
        let name = "icon_\(size)x\(size)" + (factor == 2 ? "@2x" : "") + ".png"
        guard let png = image.representation(using: .png, properties: [:])
        else { fatalError("Could not encode \(name)") }
        try png.write(to: output.appendingPathComponent(name), options: .atomic)
    }
}
