// 画 Porthole 的 App 图标：深色圆角方块上一个白色圆环（舷窗），窗里偏右下一个白点（窗外的光）。
// 只用系统 CoreGraphics，不依赖第三方工具。由 scripts/make-icon.sh 调用：
//   swift scripts/make-icon.swift <输出 PNG 路径> [边长，默认 1024]
import AppKit
import CoreGraphics

let args = CommandLine.arguments
guard args.count >= 2 else {
    FileHandle.standardError.write("用法: swift make-icon.swift <out.png> [size]\n".data(using: .utf8)!)
    exit(1)
}
let outPath = args[1]
let size = args.count >= 3 ? Double(args[2]) ?? 1024 : 1024

// 尺寸都按 1024 画布定义，再整体缩放。按 macOS 图标规范：图标主体 824×824，四周留 100。
let unit = size / 1024
let body = CGRect(x: 100, y: 100, width: 824, height: 824)

let px = Int(size.rounded())
let space = CGColorSpace(name: CGColorSpace.sRGB)!
guard let ctx = CGContext(data: nil, width: px, height: px, bitsPerComponent: 8, bytesPerRow: 0,
                          space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { exit(1) }
ctx.scaleBy(x: unit, y: unit)
// 换成左上角为原点，下面的坐标按屏幕方向写（y 向下）。
ctx.translateBy(x: 0, y: 1024)
ctx.scaleBy(x: 1, y: -1)

// 圆角半径取 macOS 图标模板的 185（主体 824 时）。
let shape = CGPath(roundedRect: body, cornerWidth: 185, cornerHeight: 185, transform: nil)

// 1. 底部一层很淡的投影，让图标在 Dock 里有一点立体感。
ctx.saveGState()
ctx.setShadow(offset: CGSize(width: 0, height: -10), blur: 24,
              color: CGColor(srgbRed: 0, green: 0, blue: 0, alpha: 0.28))
ctx.addPath(shape)
ctx.setFillColor(CGColor(srgbRed: 0.06, green: 0.067, blue: 0.08, alpha: 1))
ctx.fillPath()
ctx.restoreGState()

// 2. 主体：近黑色，上浅下深一点点，几乎看不出渐变，只是不显得死板。
ctx.saveGState()
ctx.addPath(shape)
ctx.clip()
let gradient = CGGradient(colorsSpace: space, colors: [
    CGColor(srgbRed: 0.125, green: 0.133, blue: 0.153, alpha: 1),  // #202227
    CGColor(srgbRed: 0.055, green: 0.059, blue: 0.071, alpha: 1),  // #0E0F12
] as CFArray, locations: [0, 1])!
ctx.drawLinearGradient(gradient, start: CGPoint(x: 512, y: body.minY), end: CGPoint(x: 512, y: body.maxY), options: [])
ctx.restoreGState()

// 3. 舷窗：白色圆环。
let center = CGPoint(x: 512, y: 512)
let ringRadius = 232.0, ringWidth = 66.0
ctx.setStrokeColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
ctx.setLineWidth(ringWidth)
ctx.addEllipse(in: CGRect(x: center.x - ringRadius, y: center.y - ringRadius, width: ringRadius * 2, height: ringRadius * 2))
ctx.strokePath()

// 4. 窗外的光：偏右下的白点。
let dotOffset = 50.0, dotRadius = 98.0
ctx.setFillColor(CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1))
ctx.addEllipse(in: CGRect(x: center.x + dotOffset - dotRadius, y: center.y + dotOffset - dotRadius,
                          width: dotRadius * 2, height: dotRadius * 2))
ctx.fillPath()

guard let image = ctx.makeImage(),
      let data = NSBitmapImageRep(cgImage: image).representation(using: .png, properties: [:]) else { exit(1) }
try data.write(to: URL(fileURLWithPath: outPath))
