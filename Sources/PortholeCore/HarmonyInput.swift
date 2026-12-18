import Foundation

// MARK: - 键码

/// HarmonyOS KeyCode（`uinput -K -d <code> -u <code>` 注入）。字母 / 数字 / 符号 / 方向键在真机上标定过。
public enum HarmonyKeymap {
    public static let home = 1
    public static let back = 2
    public static let power = 18
    /// 多任务（KEYCODE_APPSELECT）。
    public static let recents = 2720
    public static let enter = 2054

    static let altLeft = 2045
    static let shiftLeft = 2047
    static let ctrlLeft = 2072

    /// USB HID usage（见 `HidKeymap.hidUsage(forMacKeyCode:)`）→ HarmonyOS KeyCode。修饰键返回 nil。
    public static func keycode(forHidUsage usage: UInt8) -> Int? {
        switch usage {
        case 0x04...0x1D: return 2017 + Int(usage - 0x04)   // A-Z
        case 0x1E...0x26: return 2001 + Int(usage - 0x1E)   // 1-9
        case 0x27: return 2000                              // 0
        case 0x28: return enter
        case 0x29: return 2070  // Escape
        case 0x2A: return 2055  // 退格
        case 0x2B: return 2049  // Tab
        case 0x2C: return 2050  // 空格
        case 0x2D: return 2057  // -
        case 0x2E: return 2058  // =
        case 0x2F: return 2059  // [
        case 0x30: return 2060  // ]
        case 0x31: return 2061  // \
        case 0x33: return 2062  // ;
        case 0x34: return 2063  // '
        case 0x35: return 2056  // `
        case 0x36: return 2043  // ,
        case 0x37: return 2044  // .
        case 0x38: return 2064  // /
        case 0x39: return 2074  // CapsLock
        case 0x3A...0x45: return 2090 + Int(usage - 0x3A)   // F1-F12
        case 0x4A: return 2081  // Home（行首）
        case 0x4B: return 2068  // Page Up
        case 0x4C: return 2071  // 前向删除
        case 0x4D: return 2082  // End（行尾）
        case 0x4E: return 2069  // Page Down
        case 0x4F: return 2015  // →
        case 0x50: return 2014  // ←
        case 0x51: return 2013  // ↓
        case 0x52: return 2012  // ↑
        default: return nil
        }
    }

    /// Mac 修饰键 → 要一起按住的键。⌘ 当 Ctrl 发，和安卓那边一致（⌘C / ⌘A / ⌘Z）。
    public static func modifierKeycodes(control: Bool, shift: Bool, option: Bool, command: Bool) -> [Int] {
        var keys: [Int] = []
        if control || command { keys.append(ctrlLeft) }
        if shift { keys.append(shiftLeft) }
        if option { keys.append(altLeft) }
        return keys
    }

    /// 一次完整按键（按下修饰键 → 按下抬起主键 → 倒序抬起修饰键）的 uinput 参数。
    /// 每条 hdc shell 要 150–300 ms，所以一个键一条命令，不分开发按下和抬起。
    public static func uinputPress(_ key: Int, modifiers: [Int] = []) -> [String] {
        var args = ["-K"]
        for m in modifiers { args += ["-d", String(m)] }
        args += ["-d", String(key), "-u", String(key)]
        for m in modifiers.reversed() { args += ["-u", String(m)] }
        return args
    }
}

// MARK: - 滚动

/// scrcpy 约定的滚动量（[-1, 1]，正数 = 往上，看上面的内容）累加成整格，交给 `Driver.mouseScroll`。
public struct HarmonyScrollAccumulator: Sendable {
    public static let ticksPerUnit: Float = 3
    private var remainder: Float = 0

    public init() {}

    /// 返回这次要滚的整格数：正数 = 往下滚，负数 = 往上滚，0 = 先攒着。
    public mutating func add(vscroll: Float) -> Int {
        let delta = -vscroll * Self.ticksPerUnit
        if delta != 0, remainder != 0, (delta > 0) != (remainder > 0) { remainder = 0 } // 换方向清掉余量
        remainder += delta
        let whole = remainder.rounded(.towardZero)
        remainder -= whole
        return Int(whole)
    }
}

// MARK: - shell

public enum HosShell {
    /// 单引号包起来给设备 shell，内部的 ' 写成 '\''。
    public static func singleQuoted(_ s: String) -> String {
        "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// 把一段文字输入到手机当前焦点（⌘V 粘贴用，中文也行）：按行拆开，行间按回车。
    public static func textInputCommand(_ text: String) -> String? {
        let lines = text.replacingOccurrences(of: "\r\n", with: "\n").split(separator: "\n", omittingEmptySubsequences: false)
        var parts: [String] = []
        for (i, line) in lines.enumerated() {
            if i > 0 { parts.append("uinput -K -d \(HarmonyKeymap.enter) -u \(HarmonyKeymap.enter)") }
            if !line.isEmpty { parts.append("uitest uiInput text \(singleQuoted(String(line)))") }
        }
        return parts.isEmpty ? nil : parts.joined(separator: "; ")
    }
}

// MARK: - 编码参数

/// 画质设置 → 投屏组件启动参数。它只认整数倍缩小（1-5）和 15/30/60/120 帧。
/// 只出 H.264：hosScrcpy 1.0.20 里带的所有 libscrcpy_server 版本都只有 OH_AVCODEC_MIMETYPE_VIDEO_AVC，
/// 没有选编码格式的参数（`-m 0` 和编码无关），所以控制台里的 H.265 选项对鸿蒙不起作用。
public struct HosCastParams: Equatable, Sendable {
    public static let frameRates = [15, 30, 60, 120]

    public let scale: Int
    public let frameRate: Int
    public let bitRate: Int

    public static func make(config: VideoConfig, screenLongSide: Int) -> HosCastParams {
        let maxSize = max(1, Int(config.maxSize) ?? 1440)
        // 取最接近 maxSize 的整数倍。原来向上取整，长边只要比 maxSize 大一点就砍掉一半
        // （2848 长边的屏幕在「清晰」1920 档下只有 1424）。
        let scale = screenLongSide > 0
            ? min(5, max(1, Int((Double(screenLongSide) / Double(maxSize)).rounded())))
            : 2
        let fps = Int(config.maxFps) ?? 60
        // 组件启动时按「120 Hz ÷ frameRate」定跳帧间隔（虚拟屏 skipFrameInterval），之后不再改。
        // LTPO 屏平时常降到 60 Hz，请求 60 时实测只有 30 帧左右。所以请求目标帧率的两倍，
        // 屏幕在 60 Hz 时也能到目标帧率（屏幕在 120 Hz 时会多出帧，最多 120）。
        let frameRate = frameRates.first { $0 >= min(120, fps * 2) } ?? 120
        let bitRate = Int(config.bitRate) ?? 8_000_000
        return HosCastParams(scale: scale, frameRate: frameRate, bitRate: bitRate)
    }

    public var arguments: String {
        "-m 0 -scale \(scale) -frameRate \(frameRate) -bitRate \(bitRate) -iFrameInterval 2000"
    }
}

// MARK: - 设备端组件

/// `uitest --version` 的版本号（如 7.0.0.1），按段比较，缺的段当 0。
public struct UitestVersion: Comparable, Sendable, CustomStringConvertible {
    public let parts: [Int]

    public init?(_ output: String) {
        let token = output.split(whereSeparator: { $0.isWhitespace }).first {
            $0.contains(where: \.isNumber) && $0.allSatisfy { $0.isNumber || $0 == "." }
        }
        guard let token else { return nil }
        let parts = token.split(separator: ".").compactMap { Int($0) }
        guard !parts.isEmpty else { return nil }
        self.parts = parts
    }

    public var description: String { parts.map(String.init).joined(separator: ".") }

    private static func padded(_ a: UitestVersion, _ b: UitestVersion) -> ([Int], [Int]) {
        let n = max(a.parts.count, b.parts.count)
        return (a.parts + Array(repeating: 0, count: n - a.parts.count),
                b.parts + Array(repeating: 0, count: n - b.parts.count))
    }

    public static func == (a: UitestVersion, b: UitestVersion) -> Bool {
        let (x, y) = padded(a, b)
        return x == y
    }

    public static func < (a: UitestVersion, b: UitestVersion) -> Bool {
        let (x, y) = padded(a, b)
        return x.lexicographicallyPrecedes(y)
    }
}

/// 从 DevEco 的 hosScrcpy jar 里挑设备端组件（jar 内条目名）。
public enum HosComponents {
    /// 只支持走 abstract socket 的 unix 版投屏组件（HarmonyOS NEXT）。
    public static let minimumUitest = UitestVersion("6.0.2.1")!

    /// 投屏组件。uitest 7.x 的 ROM 上只有 6.8 能加载（6.9 protobuf 符号不匹配，6.5 及以前虚拟屏 ABI 不兼容）。
    /// 返回 nil = 不支持（模拟器没有 x86_64 版，或系统太旧）。
    public static func castingLibrary(uitest: UitestVersion, isEmulator: Bool) -> String? {
        if isEmulator { return nil }
        if uitest >= UitestVersion("7.0.0.0")! { return "libscrcpy/libscrcpy_server_unix_6.8-20260801.z.so" }
        if uitest >= minimumUitest { return "libscrcpy/libscrcpy_server_unix_6.5-20260313.z.so" }
        return nil
    }

    /// 控制组件：1.1.12 监听 tcp:8012（真机 uitest 7.0.0.1 上验证过）。
    public static func agentLibrary(isX86: Bool) -> String {
        isX86 ? "uitest_agent_x86_1.1.12.so" : "uitest_agent_1.1.12.so"
    }
}
