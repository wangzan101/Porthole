// 画 README 顶部的下载按钮：圆角按钮，左边下载图标，右边主标题加一行小字，带轻微渐变和投影。
// 浅色主题用黑色按钮，深色主题用白色按钮，README 里用 <picture> 按访问者的主题切换。
//   swift scripts/make-readme-button.swift <输出 PNG> <light|dark> <主标题> <小字>
// 输出 2 倍图，画布 320×92（按钮 300×72，四周留出投影的位置）；README 里按 width="320" 显示。
import AppKit

let args = CommandLine.arguments
guard args.count >= 5, args[2] == "light" || args[2] == "dark" else {
    FileHandle.standardError.write("用法: swift make-readme-button.swift <out.png> <light|dark> <主标题> <小字>\n".data(using: .utf8)!)
    exit(1)
}
let output = args[1], dark = args[2] == "dark", title = args[3], subtitle = args[4]
let canvasW = 320.0, canvasH = 92.0, scale = 2.0
let button = NSRect(x: 10, y: 6, width: 300, height: 72)
let radius = 18.0

func rgb(_ hex: UInt32, _ alpha: Double = 1) -> NSColor {
    NSColor(srgbRed: Double((hex >> 16) & 0xff) / 255, green: Double((hex >> 8) & 0xff) / 255,
            blue: Double(hex & 0xff) / 255, alpha: alpha)
}
// 浅色主题：深灰到黑的渐变、白字；深色主题：白到浅灰、黑字。
let top = dark ? rgb(0xFFFFFF) : rgb(0x3A3A3C)
let bottom = dark ? rgb(0xE5E5EA) : rgb(0x1C1C1E)
let ink = dark ? rgb(0x1D1D1F) : rgb(0xFFFFFF)
let subInk = dark ? rgb(0x1D1D1F, 0.6) : rgb(0xFFFFFF, 0.68)
let shadow = dark ? rgb(0x000000, 0.55) : rgb(0x000000, 0.22)
let rim = dark ? rgb(0xFFFFFF, 0.9) : rgb(0xFFFFFF, 0.16)

let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: Int(canvasW * scale), pixelsHigh: Int(canvasH * scale),
                           bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                           colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
rep.size = NSSize(width: canvasW, height: canvasH)
NSGraphicsContext.saveGraphicsState()
// 左上角为原点、y 向下：CTM 翻转，再告诉 AppKit 这是翻转过的，文字才是正的。
let base = NSGraphicsContext(bitmapImageRep: rep)!
NSGraphicsContext.current = NSGraphicsContext(cgContext: base.cgContext, flipped: true)
let cg = base.cgContext
cg.translateBy(x: 0, y: canvasH)
cg.scaleBy(x: 1, y: -1)

let shape = NSBezierPath(roundedRect: button, xRadius: radius, yRadius: radius)

// 1. 投影：往下 4pt、模糊 10pt。
NSGraphicsContext.saveGraphicsState()
let drop = NSShadow()
drop.shadowColor = shadow
drop.shadowOffset = NSSize(width: 0, height: -4)   // 翻转坐标里负值是向下
drop.shadowBlurRadius = 10
drop.set()
bottom.setFill()
shape.fill()
NSGraphicsContext.restoreGraphicsState()

// 2. 按钮本体：上亮下暗的渐变。
NSGradient(starting: top, ending: bottom)!.draw(in: shape, angle: 90)

// 3. 一圈很细的内描边，让边缘更清楚（浅色按钮上是白色高光，深色上几乎看不见）。
rim.setStroke()
let edge = NSBezierPath(roundedRect: button.insetBy(dx: 0.5, dy: 0.5), xRadius: radius - 0.5, yRadius: radius - 0.5)
edge.lineWidth = 1
edge.stroke()

// 4. 图标和两行文字作为一组水平居中。
let titleText = NSAttributedString(string: title, attributes: [
    .font: NSFont.systemFont(ofSize: 20, weight: .semibold), .foregroundColor: ink, .kern: 0.2,
])
let subText = NSAttributedString(string: subtitle, attributes: [
    .font: NSFont.systemFont(ofSize: 12, weight: .medium), .foregroundColor: subInk,
])
let titleSize = titleText.size(), subSize = subText.size()
let iconSize = 26.0, gap = 14.0, lineGap = 1.0
let textW = max(titleSize.width, subSize.width)
let left = button.minX + (button.width - (iconSize + gap + textW)) / 2
let midY = button.midY

// 下载图标：圆圈里一个向下的箭头（自己画，不用 SF Symbols）。
ink.setStroke()
let ring = NSBezierPath(ovalIn: NSRect(x: left + 1, y: midY - iconSize / 2 + 1, width: iconSize - 2, height: iconSize - 2))
ring.lineWidth = 2
ring.stroke()
let cx = left + iconSize / 2
let arrow = NSBezierPath()
arrow.lineWidth = 2.2
arrow.lineCapStyle = .round
arrow.lineJoinStyle = .round
arrow.move(to: NSPoint(x: cx, y: midY - 6.5))
arrow.line(to: NSPoint(x: cx, y: midY + 6))
arrow.move(to: NSPoint(x: cx - 5, y: midY + 1.2))
arrow.line(to: NSPoint(x: cx, y: midY + 6.2))
arrow.line(to: NSPoint(x: cx + 5, y: midY + 1.2))
arrow.stroke()

let blockH = titleSize.height + lineGap + subSize.height
let textX = left + iconSize + gap
titleText.draw(at: NSPoint(x: textX, y: midY - blockH / 2))
subText.draw(at: NSPoint(x: textX, y: midY - blockH / 2 + titleSize.height + lineGap))

NSGraphicsContext.restoreGraphicsState()
guard let png = rep.representation(using: .png, properties: [:]) else { exit(1) }
try! png.write(to: URL(fileURLWithPath: output))
