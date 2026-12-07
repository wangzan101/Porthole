import AppKit
import SwiftUI
import PortholeCore

// 控制台用的小组件：圆角分组、分组里的行、区标题、状态胶囊、导航键组、手机缩略图。

/// 分组底色：浅色模式白底，深色模式比窗口略亮一点的灰。
private let groupFill = Color(nsColor: NSColor(name: nil) { appearance in
    appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        ? NSColor(white: 1, alpha: 0.05)
        : NSColor.white
})

/// 圆角分组容器：子视图之间自动加分隔线（像系统设置那样）。
struct SettingsGroup<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(spacing: 0) {
            Group(subviews: content) { subviews in
                ForEach(Array(subviews.enumerated()), id: \.element.id) { index, subview in
                    if index > 0 { Divider().padding(.leading, 12) }
                    subview
                }
            }
        }
        .groupChrome()
    }
}

extension View {
    /// 分组外观：圆角底色 + 细描边。设备列表是滚动视图，直接用这个，不走 SettingsGroup。
    func groupChrome() -> some View {
        background(groupFill, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator, lineWidth: 0.5).allowsHitTesting(false))
    }
}

/// 分组里的一行：左边标题（可带一行灰色说明），右边控件。
struct GroupRow<Trailing: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var trailing: Trailing

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            trailing.fixedSize()
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
        .frame(minHeight: 40)
    }
}

/// 区标题：13 号半粗 + 可选的灰色旁注。
struct SectionHeader: View {
    let title: String
    var note: String? = nil

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(title).font(.system(size: 13, weight: .semibold))
            if let note {
                Text(note).font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(.leading, 4)
        .padding(.bottom, 6)
    }
}

/// 设备行名字旁的状态胶囊：镜像中绿、处理中灰带转圈、要留意的橙。
struct StatusPill: View {
    let state: ConnectionState

    private var color: Color {
        switch state.tone {
        case .active: return .green
        case .busy: return .secondary
        case .warning: return .orange
        }
    }

    var body: some View {
        HStack(spacing: 4) {
            if state.tone == .busy && state.isBusy {
                ProgressView().controlSize(.mini).scaleEffect(0.7).frame(width: 10, height: 10)
            } else {
                Circle().fill(color).frame(width: 6, height: 6)
            }
            Text(state.shortLabel)
        }
        .font(.caption2.weight(.medium))
        .foregroundStyle(color)
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(color.opacity(0.14), in: Capsule())
        .help(state.detail ?? state.title)
        .fixedSize()
    }
}

/// 返回 / 主页 / 多任务三个连在一起的图标按钮。
struct NavKeyGroup: View {
    let enabled: Bool
    let onKey: (UInt32) -> Void

    private let keys: [(title: String, symbol: String, code: UInt32)] = [
        ("返回", "chevron.backward", KeycodeMap.back),
        ("主页", "circle", KeycodeMap.home),
        ("多任务", "square.on.square", KeycodeMap.appSwitch),
    ]

    var body: some View {
        ControlGroup {
            ForEach(keys, id: \.code) { key in
                Button { onKey(key.code) } label: {
                    Image(systemName: key.symbol)
                }
                .help(key.title)
                .accessibilityLabel(key.title)
            }
        }
        .controlSize(.small)
        .fixedSize()
        .disabled(!enabled)
    }
}

/// 设备行左边的小手机：镜像中显示实时画面（鼠标移上去出「显示」，点一下跳到镜像窗口），
/// 没在镜像时是灰色机身。
struct PhoneThumbnail: View {
    static let size = CGSize(width: 44, height: 90)

    let image: CGImage?
    /// 镜像中：可点、hover 有遮罩。
    let live: Bool
    var onShow: () -> Void = {}

    @State private var hovering = false

    private var screenBox: CGSize { CGSize(width: Self.size.width - 4, height: Self.size.height - 4) }

    var body: some View {
        Button(action: onShow) { phone }
            .buttonStyle(.borderless)
            .disabled(!live)
            .onHover { hovering = $0 }
            .help(live ? "显示镜像窗口" : "")
            .accessibilityLabel("显示镜像窗口")
            .animation(.easeOut(duration: 0.12), value: hovering)
    }

    private var phone: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 9)
                .fill(live ? Color.black : Color.secondary.opacity(0.16))
            if let image {
                let fit = ThumbnailSize.fit(width: image.width, height: image.height, into: screenBox)
                Image(decorative: image, scale: 1)
                    .resizable()
                    .interpolation(.medium)
                    .frame(width: fit.width, height: fit.height)
                    .clipShape(RoundedRectangle(cornerRadius: 7))
            } else {
                Image(systemName: "iphone")
                    .font(.system(size: 18))
                    .foregroundStyle(live ? Color.white.opacity(0.35) : Color.secondary)
            }
            if live && hovering {
                RoundedRectangle(cornerRadius: 9).fill(.black.opacity(0.45))
                Text("显示").font(.caption.weight(.semibold)).foregroundStyle(.white)
            }
        }
        .frame(width: Self.size.width, height: Self.size.height)
        .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(.separator, lineWidth: 0.5).allowsHitTesting(false))
        .contentShape(RoundedRectangle(cornerRadius: 9))
    }
}
