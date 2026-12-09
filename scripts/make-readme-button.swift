// 画 README 顶部的下载按钮：圆角按钮，左边一个下载图标，右边文字。
// 浅色主题用黑底白字，深色主题用白底黑字，README 里用 <picture> 按访问者的主题切换。
//   swift scripts/make-readme-button.swift <输出 PNG> <light|dark> <按钮文字>
// 输出 2 倍图，尺寸 480×112 像素；README 里按 240×56 显示。
import AppKit

let args = CommandLine.arguments
guard args.count >= 4, args[2] == "light" || args[2] == "dark" else {
    FileHandle.standardError.write("用法: swift make-readme-button.swift <out.png> <light|dark> <文字>\n".data(using: .utf8)!)
    exit(1)
}
let output = args[1], dark = args[2] == "dark", label = args[3]
let width = 240.0, height = 56.0, scale = 2.0

func rgb(_ hex: UInt32) -> NSColor {
    NSColor(srgbRed: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255, alpha: 1)
}
// 浅色主题：黑底白字；深色主题反过来。和 Porthole 黑色图标呼应。
let fill = dark ? rgb(0xF5F5F7) : rgb(0x1D1D1F)
let ink = dark ? rgb(0x1D1D1F) : rgb(0xFFFFFF)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(width * scale), pixelsHigh: Int(height * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: width, height: height)
NSGraphicsContext.saveGraphicsState()
// flipped: 左上角为原点，y 向下。
NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep).map {
    NSGraphicsContext(cgContext: $0.cgContext, flipped: true)
}
let cg = NSGraphicsContext.current!.cgContext
cg.translateBy(x: 0, y: height)
cg.scaleBy(x: 1, y: -1)

// 1. 按钮底：整个画布就是按钮，圆角 14。
fill.setFill()
NSBezierPath(roundedRect: NSRect(x: 0, y: 0, width: width, height: height), xRadius: 14, yRadius: 14).fill()

// 2. 文字和图标一起水平居中。
let font = NSFont.systemFont(ofSize: 19, weight: .semibold)
let text = NSAttributedString(string: label, attributes: [.font: font, .foregroundColor: ink])
let textSize = text.size()
let iconSize = 20.0, gap = 10.0
let contentWidth = iconSize + gap + textSize.width
let left = (width - contentWidth) / 2
let midY = height / 2

// 下载图标：向下的箭头落在一条底线上（自己画，不用 SF Symbols）。
ink.setStroke()
let icon = NSBezierPath()
icon.lineWidth = 2.4
icon.lineCapStyle = .round
icon.lineJoinStyle = .round
let cx = left + iconSize / 2, top = midY - iconSize / 2
icon.move(to: NSPoint(x: cx, y: top + 1))                       // 竖线
icon.line(to: NSPoint(x: cx, y: top + 13))
icon.move(to: NSPoint(x: cx - 6, y: top + 7.5))                 // 箭头
icon.line(to: NSPoint(x: cx, y: top + 13.5))
icon.line(to: NSPoint(x: cx + 6, y: top + 7.5))
icon.move(to: NSPoint(x: left + 1.5, y: top + 19))              // 底线
icon.line(to: NSPoint(x: left + iconSize - 1.5, y: top + 19))
icon.stroke()

text.draw(at: NSPoint(x: left + iconSize + gap, y: midY - textSize.height / 2))

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: output))
