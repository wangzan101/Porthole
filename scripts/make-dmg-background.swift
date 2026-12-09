// 画 DMG 安装窗口的背景：浅色底，左边放 Porthole、右边放「应用程序」，中间一个箭头，底部一行提示。
// 图标位置由 scripts/dmg-settings.py 决定，两边要对得上：窗口 660×400，图标中心 (180, 180) 和 (480, 180)。
//   swift scripts/make-dmg-background.swift <输出 PNG 路径> <倍数 1 或 2>
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 3, let scale = Double(args[2]) else {
    FileHandle.standardError.write("用法: swift make-dmg-background.swift <out.png> <scale>\n".data(using: .utf8)!)
    exit(1)
}
let width = 660.0, height = 400.0

let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: Int(width * scale), height: Int(height * scale), bitsPerComponent: 8,
                          bytesPerRow: 0, space: space,
                          bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.scaleBy(x: scale, y: scale)
// 换成左上角为原点（y 向下），和 Finder 里的坐标一致。
ctx.translateBy(x: 0, y: height)
ctx.scaleBy(x: 1, y: -1)

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> CGColor {
    CGColor(srgbRed: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255, alpha: alpha)
}

// 1. 底色：很浅的灰，上亮下暗一点点。
let gradient = CGGradient(colorsSpace: space, colors: [rgb(0xFAFBFC), rgb(0xECEFF3)] as CFArray,
                          locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: 0, y: height), options: [])

// 2. 箭头：从左图标右侧指向右图标左侧，轻微上拱。
let start = CGPoint(x: 268, y: 186), end = CGPoint(x: 392, y: 186)
let arrow = CGMutablePath()
arrow.move(to: start)
arrow.addQuadCurve(to: end, control: CGPoint(x: 330, y: 156))
ctx.setStrokeColor(rgb(0x8A94A3))
ctx.setLineWidth(3.5)
ctx.setLineCap(.round)
ctx.setLineJoin(.round)
ctx.addPath(arrow)
ctx.strokePath()
// 箭头尖：沿曲线末端的切线方向（从控制点指向终点）。
let angle = atan2(end.y - 156, end.x - 330)
let headLength = 13.0
for side in [-1.0, 1.0] {
    let a = angle + Double.pi - side * Double.pi / 5.5
    ctx.move(to: end)
    ctx.addLine(to: CGPoint(x: end.x + headLength * cos(a), y: end.y + headLength * sin(a)))
}
ctx.strokePath()

// 3. 底部提示：中文一行，英文小一号。文字用 AppKit 画，需要切回 y 向上的坐标。
func drawCentered(_ text: String, y: Double, size: Double, weight: NSFont.Weight, color: CGColor) {
    let attrs: [NSAttributedString.Key: Any] = [
        .font: NSFont.systemFont(ofSize: size, weight: weight),
        .foregroundColor: NSColor(cgColor: color)!,
    ]
    let line = NSAttributedString(string: text, attributes: attrs)
    let textSize = line.size()
    NSGraphicsContext.saveGraphicsState()
    NSGraphicsContext.current = NSGraphicsContext(cgContext: ctx, flipped: true)
    line.draw(at: NSPoint(x: (width - textSize.width) / 2, y: y))
    NSGraphicsContext.restoreGraphicsState()
}
drawCentered("把 Porthole 拖到「应用程序」文件夹，即可完成安装", y: 300, size: 15, weight: .medium, color: rgb(0x3F4652))
drawCentered("Drag Porthole to Applications to install", y: 325, size: 12, weight: .regular, color: rgb(0x8A94A3))

guard let image = ctx.makeImage() else { exit(1) }
let rep = NSBitmapImageRep(cgImage: image)
rep.size = NSSize(width: width, height: height)  // 标成 72 dpi 的 660×400，@2x 图 Finder 才会按高清显示
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: args[1]))
