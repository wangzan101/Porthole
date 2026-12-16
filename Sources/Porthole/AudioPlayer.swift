import AVFoundation
import Foundation
import os
import PortholeCore

/// 实时播放来自 scrcpy-server 的原始 PCM 音频流（48kHz / 立体声 / 16-bit LE）。
/// 转换为 macOS AVAudioEngine 最稳定的标准 Float32 非交错格式播放，避免 Int16 隐式转换兼容问题。
final class AudioPlayer: @unchecked Sendable {
    private static let log = Logger(subsystem: "io.github.wangzan101.porthole", category: "audio-player")
    private let lock = NSLock()
    private var engine: AVAudioEngine?
    private var playerNode: AVAudioPlayerNode?
    private var format: AVAudioFormat?
    private var pendingBuffers = 0
    private var stopped = false
    private var loggedFirstPacket = false
    private var configObserver: NSObjectProtocol?

    /// 最多允许排队的音频块数量（每块约 10~20ms，上限 ~240ms，避免声音滞后）。
    private let maxPendingBuffers = 12

    init() {
        // 标准 Float32 deinterleaved（非交错）格式，AVAudioEngine 无需底层格式适配即可原生播放。
        format = AVAudioFormat(
            standardFormatWithSampleRate: AudioStreamParser.sampleRate,
            channels: AudioStreamParser.channelCount
        )
    }

    deinit {
        stop()
    }

    /// 把一帧原始 16-bit LE 立体声交错 PCM 数据转成 Float32 后送入播放队列。
    func enqueuePCM(_ bytes: [UInt8]) {
        let bytesPerInputFrame = 4 // 2 channels * 2 bytes (Int16 LE)
        let frameCountInt = bytes.count / bytesPerInputFrame
        guard frameCountInt > 0 else { return }

        lock.lock()
        if stopped {
            lock.unlock()
            return
        }
        guard let fmt = format else {
            lock.unlock()
            return
        }
        if engine == nil || playerNode == nil {
            setupEngineLocked(format: fmt)
        }
        guard let eng = engine, let node = playerNode else {
            lock.unlock()
            return
        }
        if !eng.isRunning {
            do {
                try eng.start()
            } catch {
                Self.log.error("AVAudioEngine 启动失败: \(error.localizedDescription, privacy: .public)")
                lock.unlock()
                return
            }
        }
        if !node.isPlaying {
            node.play()
        }
        if pendingBuffers >= maxPendingBuffers {
            lock.unlock()
            return
        }

        let frameCount = AVAudioFrameCount(frameCountInt)
        guard let pcmBuffer = AVAudioPCMBuffer(pcmFormat: fmt, frameCapacity: frameCount),
              let channelData = pcmBuffer.floatChannelData else {
            lock.unlock()
            return
        }
        pcmBuffer.frameLength = frameCount
        let left = channelData[0]
        let right = channelData[1]
        let scale: Float = 1.0 / 32768.0
        bytes.withUnsafeBytes { raw in
            let src = raw.bindMemory(to: Int16.self)
            for i in 0..<frameCountInt {
                let l = Int16(littleEndian: src[i * 2])
                let r = Int16(littleEndian: src[i * 2 + 1])
                left[i] = Float(l) * scale
                right[i] = Float(r) * scale
            }
        }

        if !loggedFirstPacket {
            loggedFirstPacket = true
            Self.log.notice("开始调度 Float32 PCM 播放（frames=\(frameCountInt), engineRunning=\(eng.isRunning), nodePlaying=\(node.isPlaying)）")
        }
        pendingBuffers += 1
        lock.unlock()

        node.scheduleBuffer(pcmBuffer) { [weak self] in
            guard let self else { return }
            self.lock.lock()
            if self.pendingBuffers > 0 { self.pendingBuffers -= 1 }
            self.lock.unlock()
        }
    }

    /// 复位接收状态（新连接开始前调用）。
    func prepare() {
        lock.lock()
        stopped = false
        loggedFirstPacket = false
        lock.unlock()
    }

    /// 停止播放并清理引擎（断开镜像或退出时调用）。
    func stop() {
        lock.lock()
        stopped = true
        let obs = configObserver
        configObserver = nil
        let node = playerNode
        let eng = engine
        playerNode = nil
        engine = nil
        pendingBuffers = 0
        loggedFirstPacket = false
        lock.unlock()

        if let obs { NotificationCenter.default.removeObserver(obs) }
        node?.stop()
        eng?.stop()
        eng?.reset()
    }

    private func setupEngineLocked(format fmt: AVAudioFormat) {
        let eng = AVAudioEngine()
        let node = AVAudioPlayerNode()
        eng.attach(node)
        eng.connect(node, to: eng.mainMixerNode, format: fmt)
        do {
            try eng.start()
            node.play()
        } catch {
            Self.log.error("初始化播放引擎失败: \(error.localizedDescription, privacy: .public)")
        }
        engine = eng
        playerNode = node

        if configObserver == nil {
            configObserver = NotificationCenter.default.addObserver(
                forName: .AVAudioEngineConfigurationChange,
                object: eng,
                queue: nil
            ) { [weak self] _ in
                self?.handleConfigurationChange()
            }
        }
    }

    private func handleConfigurationChange() {
        lock.lock()
        let isStopped = stopped
        let obs = configObserver
        configObserver = nil
        let oldNode = playerNode
        let oldEng = engine
        playerNode = nil
        engine = nil
        pendingBuffers = 0
        loggedFirstPacket = false
        lock.unlock()

        if let obs { NotificationCenter.default.removeObserver(obs) }
        oldNode?.stop()
        oldEng?.stop()
        if !isStopped {
            print("[audio] Mac 音频输出设备变化，下次音频帧到达时自动重建播放引擎")
        }
    }
}
