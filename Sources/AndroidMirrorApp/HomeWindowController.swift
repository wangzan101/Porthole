import AppKit
import SwiftUI
import AndroidMirrorCore

/// 设备列表窗口（启动即显示）：列出 USB / WiFi / 模拟器设备，点「连接」开始镜像；底部可无线连接。
final class HomeWindowController: NSWindowController, NSWindowDelegate {
    let model: HubModel

    init(model: HubModel) {
        self.model = model
        let hosting = NSHostingController(rootView: HomeView(model: model))
        hosting.sizingOptions = [.preferredContentSize]
        let win = NSWindow(contentViewController: hosting)
        win.title = "Android Mirror"
        win.styleMask = [.titled, .closable, .miniaturizable]
        win.isReleasedWhenClosed = false
        win.setContentSize(hosting.view.fittingSize)
        super.init(window: win)
        win.delegate = self
        win.center()
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    func showHome() {
        model.startPolling()
        window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    func hideHome() {
        window?.orderOut(nil)
        model.stopPolling()
    }

    func windowWillClose(_ notification: Notification) {
        model.stopPolling()
    }
}

// MARK: - SwiftUI

struct HomeView: View {
    @Bindable var model: HubModel

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("设备").font(.headline)
            deviceSection
            Divider()
            wirelessSection
            HStack {
                Spacer()
                Button("设置…") { model.onOpenSettings?() }
            }
        }
        .padding(20)
        .frame(width: 420)
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private var deviceSection: some View {
        if !model.hasLoaded {
            HStack { Spacer(); ProgressView().controlSize(.small); Spacer() }
                .frame(minHeight: 120)
        } else if model.devices.isEmpty {
            VStack(spacing: 8) {
                Image(systemName: "cable.connector")
                    .font(.system(size: 30))
                    .foregroundStyle(.secondary)
                Text("未检测到设备").font(.body.weight(.medium))
                Text("用 USB 线连接安卓手机，并在「开发者选项」里打开「USB 调试」")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            VStack(spacing: 0) {
                ForEach(Array(model.devices.enumerated()), id: \.element.id) { index, device in
                    if index > 0 { Divider().padding(.leading, 52) }
                    DeviceRow(device: device, model: model)
                }
            }
            .background(.background.secondary, in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).strokeBorder(.separator))
        }
    }

    private var wirelessSection: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("无线连接").font(.subheadline.weight(.medium))
            HStack {
                TextField("手机 IP，如 192.168.1.8:5555", text: $model.manualHost)
                    .textFieldStyle(.roundedBorder)
                    .onSubmit { Task { await model.connectManual() } }
                    .disabled(model.manualBusy)
                if model.manualBusy {
                    ProgressView().controlSize(.small)
                }
                Button("连接") { Task { await model.connectManual() } }
                    .disabled(model.manualBusy || model.manualHost.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let err = model.manualError {
                Text(err).font(.caption).foregroundStyle(.red)
            } else {
                Text("手机需开启「无线调试」，或先用 USB 执行过 adb tcpip 5555")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

private struct DeviceRow: View {
    let device: Device
    let model: HubModel

    private var isActive: Bool { model.activeSerial == device.serial }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: device.transport == .emulator ? "desktopcomputer" : "iphone")
                .font(.system(size: 22))
                .foregroundStyle(device.isOnline ? .primary : .tertiary)
                .frame(width: 28)
            VStack(alignment: .leading, spacing: 2) {
                Text(device.displayName)
                    .font(.body.weight(.medium))
                    .lineLimit(1)
                if let hint = device.unavailableHint {
                    Label(hint, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption)
                        .foregroundStyle(.orange)
                } else {
                    HStack(spacing: 4) {
                        Image(systemName: transportIcon).imageScale(.small)
                        Text("\(device.transportLabel) · \(device.serial)").lineLimit(1).truncationMode(.middle)
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            trailing
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .contentShape(Rectangle())
    }

    private var transportIcon: String {
        switch device.transport {
        case .usb: return "cable.connector"
        case .wifi: return "wifi"
        case .emulator: return "desktopcomputer"
        }
    }

    @ViewBuilder
    private var trailing: some View {
        if isActive {
            HStack(spacing: 8) {
                if let s = model.activeState {
                    Text(s.shortLabel)
                        .font(.caption)
                        .foregroundStyle(s == .streaming ? .green : .secondary)
                }
                Button("显示") { model.onShowMirror?() }
                Button("断开") { model.onDisconnect?() }
            }
        } else if device.isOnline {
            Button("连接") { model.onConnect?(device) }
                .buttonStyle(.borderedProminent)
        }
    }
}
