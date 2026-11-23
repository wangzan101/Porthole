import AppKit
import SwiftUI
import AndroidMirrorCore

/// App 级偏好（与编码参数分开存）。
enum AppPreferences {
    private static let autoMirrorKey = "autoMirrorUsb"

    /// 插上 USB 设备（或刚点了允许调试）时自动开始镜像。默认开。
    static var autoMirrorUsb: Bool {
        get { UserDefaults.standard.object(forKey: autoMirrorKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: autoMirrorKey) }
    }
}

/// 设置窗口（⌘,）：清晰度档位 + 编码。修改即保存，并通知正在镜像的会话重连生效。
final class SettingsWindowController: NSWindowController {
    init(onChange: @escaping @MainActor (VideoConfig) -> Void) {
        let hosting = NSHostingController(rootView: SettingsView(onChange: onChange))
        hosting.sizingOptions = [.preferredContentSize]
        let win = NSWindow(contentViewController: hosting)
        win.title = "设置"
        win.styleMask = [.titled, .closable]
        win.isReleasedWhenClosed = false
        win.setContentSize(hosting.view.fittingSize)
        super.init(window: win)
        win.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func present() {
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }
}

struct SettingsView: View {
    let onChange: @MainActor (VideoConfig) -> Void

    @State private var preset: VideoPreset
    @State private var codec: String
    @State private var autoMirror = AppPreferences.autoMirrorUsb

    init(onChange: @escaping @MainActor (VideoConfig) -> Void) {
        self.onChange = onChange
        let config = Settings.load()
        _preset = State(initialValue: VideoPreset.matching(config))
        _codec = State(initialValue: config.codec)
    }

    var body: some View {
        Form {
            Section {
                Picker("清晰度", selection: $preset) {
                    ForEach(VideoPreset.allCases) { p in
                        Text(p.title).tag(p)
                    }
                }
                .pickerStyle(.segmented)
                Text(preset.summary).font(.caption).foregroundStyle(.secondary)
            }
            Section {
                Toggle("插上 USB 设备时自动开始镜像", isOn: $autoMirror)
            }
            Section {
                Picker("编码", selection: $codec) {
                    Text("H.265（更省带宽）").tag("h265")
                    Text("H.264（兼容性更好）").tag("h264")
                }
            } footer: {
                Text("修改画质或编码后，所有正在镜像的设备会自动重连生效。部分老机型不支持 H.265，连不上时请换 H.264。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(width: 440)
        .fixedSize(horizontal: false, vertical: true)
        .onChange(of: preset) { save() }
        .onChange(of: codec) { save() }
        .onChange(of: autoMirror) { AppPreferences.autoMirrorUsb = autoMirror }
    }

    private func save() {
        let config = preset.config(codec: codec)
        Settings.save(config)
        onChange(config)
    }
}
