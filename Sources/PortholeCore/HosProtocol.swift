import Foundation

// 鸿蒙（HarmonyOS NEXT）投屏协议。设备端是华为 DevEco 自带的两个 uitest 扩展：
// - libscrcpy_server_unix_<版本>（uitest 7.x 用 6.8，见 HosComponents）：屏幕采集 + H.264 编码，
//   gRPC（ScrcpyService/onStart，服务端流）跑在 abstract socket 上；
// - uitest agent：触摸 / 滚轮 / 屏幕信息，设备 tcp:8012 上的换行分隔 JSON，一问一答。

// MARK: - gRPC 分帧

/// gRPC 消息分帧：每条 = 1 字节压缩标志 + 4 字节大端长度 + protobuf。数据按块到达，可能半条或多条。
public struct GrpcMessageBuffer: Sendable {
    public static let maxMessageSize = 16 << 20
    private var pending: [UInt8] = []
    /// 流错位或收到压缩消息（我们没协商压缩）：之后不再出消息，连接应当重建。
    public private(set) var isCorrupt = false

    public init() {}

    /// gRPC 请求体：空消息（google.protobuf.Empty）。
    public static let emptyRequest: [UInt8] = [0, 0, 0, 0, 0]

    public mutating func append(_ bytes: [UInt8]) -> [[UInt8]] {
        guard !isCorrupt else { return [] }
        pending.append(contentsOf: bytes)
        var out: [[UInt8]] = []
        var offset = 0
        while pending.count - offset >= 5 {
            let compressed = pending[offset]
            let len = Int(Binary.readU32be(pending, offset + 1))
            guard compressed == 0, len <= Self.maxMessageSize else {
                isCorrupt = true
                pending.removeAll()
                return out
            }
            guard pending.count - offset - 5 >= len else { break }
            out.append(Array(pending[(offset + 5)..<(offset + 5 + len)]))
            offset += 5 + len
        }
        if offset > 0 { pending.removeFirst(offset) }
        return out
    }
}

// MARK: - protobuf（只解这里用到的部分）

enum Protobuf {
    struct Field {
        let number: Int
        let varint: UInt64?
        let bytes: ArraySlice<UInt8>?
    }

    static func fields(_ b: ArraySlice<UInt8>) -> [Field]? {
        var out: [Field] = []
        var i = b.startIndex
        while i < b.endIndex {
            guard let (key, afterKey) = varint(b, i) else { return nil }
            i = afterKey
            let number = Int(key >> 3)
            switch key & 7 {
            case 0:
                guard let (v, next) = varint(b, i) else { return nil }
                i = next
                out.append(Field(number: number, varint: v, bytes: nil))
            case 1:
                guard b.endIndex - i >= 8 else { return nil }
                i += 8
            case 2:
                guard let (len, next) = varint(b, i), len <= UInt64(b.endIndex - next) else { return nil }
                let end = next + Int(len)
                out.append(Field(number: number, varint: nil, bytes: b[next..<end]))
                i = end
            case 5:
                guard b.endIndex - i >= 4 else { return nil }
                i += 4
            default:
                return nil
            }
        }
        return out
    }

    static func varint(_ b: ArraySlice<UInt8>, _ start: Int) -> (UInt64, Int)? {
        var result: UInt64 = 0
        var shift: UInt64 = 0
        var i = start
        while i < b.endIndex {
            let c = b[i]
            i += 1
            result |= UInt64(c & 0x7F) << shift
            if c < 0x80 { return (result, i) }
            shift += 7
            if shift > 63 { return nil }
        }
        return nil
    }
}

// MARK: - 视频包

/// `ScrcpyService/onStart` 推来的一条 `ReplyMessage`：`map<string, ParamValue> payload`，
/// key 为 flags / pts / len / data。每条就是一帧 Annex-B H.264（首条为 SPS+PPS）。
public struct HosCastPacket: Equatable, Sendable {
    /// flags：8 = SPS/PPS，2 = IDR，0 = P 帧。
    public static let flagConfig = 8
    public static let flagKeyframe = 2

    public let flags: Int
    /// 毫秒。
    public let pts: UInt64
    public let data: [UInt8]

    public init(flags: Int, pts: UInt64, data: [UInt8]) {
        self.flags = flags
        self.pts = pts
        self.data = data
    }

    public var isConfig: Bool { flags == Self.flagConfig }
    public var isKeyframe: Bool { flags == Self.flagKeyframe }

    public static func parse(_ message: [UInt8]) -> HosCastPacket? {
        guard let entries = Protobuf.fields(message[...]) else { return nil }
        var flags = 0
        var pts: UInt64 = 0
        var data: [UInt8]?
        for entry in entries {
            guard let body = entry.bytes, let kv = Protobuf.fields(body),
                  let keyBytes = kv.first(where: { $0.number == 1 })?.bytes,
                  let key = String(bytes: keyBytes, encoding: .utf8),
                  let valueBytes = kv.first(where: { $0.number == 2 })?.bytes,
                  let value = Protobuf.fields(valueBytes) else { continue }
            switch key {
            case "data": data = value.first { $0.bytes != nil }?.bytes.map { Array($0) }
            case "flags": flags = Int(truncatingIfNeeded: value.first { $0.varint != nil }?.varint ?? 0)
            case "pts": pts = value.first { $0.varint != nil }?.varint ?? 0
            default: break
            }
        }
        guard let data else { return nil }
        return HosCastPacket(flags: flags, pts: pts, data: data)
    }
}

// MARK: - uitest agent（tcp:8012，换行分隔 JSON）

public enum HosAgentRequest {
    public static let module = "com.ohos.devicetest.hypiumApiHelper"
    /// `Driver.create` 返回的对象引用，`callHypiumApi` 的 Driver.* 都要带上。
    public static let driverRef = "Driver#0"

    static func encode(method: String, params: [String: Any]) -> Data {
        let object: [String: Any] = ["module": module, "method": method, "params": params]
        var d = (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data()
        d.append(0x0A)
        return d
    }

    /// 原子触摸：api = touchDown / touchMove / touchUp。坐标是手机物理像素。
    public static func gesture(_ api: String, x: Int, y: Int) -> Data {
        encode(method: "Gestures", params: ["api": api, "args": ["x": x, "y": y]])
    }

    public static func displaySize() -> Data {
        encode(method: "CtrlCmd", params: ["api": "getDisplaySize", "args": [String: Any]()])
    }

    public static func createDriver() -> Data {
        encode(method: "callHypiumApi", params: ["api": "Driver.create", "args": [Any]()])
    }

    /// 一次完整按键（按下再抬起），走已连着的 agent，每键约 110 ms（`hdc shell uinput` 要约 310 ms）。
    /// 带修饰键时用 `Driver.triggerCombineKeys`，它最多接受 3 个键；超过时返回 nil，调用方退回 uinput。
    public static func triggerKey(_ code: Int, modifiers: [Int] = []) -> Data? {
        if modifiers.isEmpty {
            return encode(method: "callHypiumApi", params: [
                "api": "Driver.triggerKey", "args": [code], "this": driverRef,
            ])
        }
        guard modifiers.count <= 2 else { return nil }
        return encode(method: "callHypiumApi", params: [
            "api": "Driver.triggerCombineKeys", "args": modifiers + [code], "this": driverRef,
        ])
    }

    /// 鼠标滚轮。`Gestures` 里的 Axis* 只当悬停，真正能滚的是它。
    /// speed 是每秒格数：默认 20 时滚 10 格要 500 ms，所以调高（实测 500 时一次 17–51 ms）。
    public static func mouseScroll(x: Int, y: Int, down: Bool, ticks: Int, speed: Int = 500) -> Data {
        encode(method: "callHypiumApi", params: [
            "api": "Driver.mouseScroll",
            "args": [["x": x, "y": y], down, ticks, NSNull(), NSNull(), speed] as [Any],
            "this": driverRef,
        ])
    }
}

public enum HosAgentReply {
    private static func object(_ line: Data) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: line)) as? [String: Any]
    }

    /// 设备报的异常（`{"result":null,"exception":"..."}`）；正常返回 nil。解析不了也算异常。
    public static func exception(_ line: Data) -> String? {
        guard let o = object(line) else { return "无法解析手机端回复" }
        if let e = o["exception"] as? String, !e.isEmpty { return e }
        return nil
    }

    /// 同一台手机被别的工具同时用着（agent 是全局串行锁）。
    public static func isBusy(_ exception: String) -> Bool {
        exception.contains("Disallow concurrent use")
    }

    public static func displaySize(_ line: Data) -> (width: Int, height: Int)? {
        guard let r = object(line)?["result"] as? [String: Any],
              let w = (r["width"] as? NSNumber)?.intValue, let h = (r["height"] as? NSNumber)?.intValue,
              w > 0, h > 0 else { return nil }
        return (w, h)
    }
}
