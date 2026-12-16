import Foundation
import AVFoundation

/// 后台保活：用一条零分贝循环音频撑住 AVAudioSession，
/// 配合 Info.plist 的 UIBackgroundModes = audio，让应用在锁屏 / 切后台后不被挂起。
/// 仅用于自用安装；上架 App Store 会被审核拒绝，可在设置页关闭。
final class BackgroundKeeper {

    static let shared = BackgroundKeeper()

    private var engine: AVAudioEngine?
    private var player: AVAudioPlayerNode?
    private var buffer: AVAudioPCMBuffer?
    private(set) var isActive = false

    private init() {}

    func start() {
        guard !isActive else { return }
        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .default, options: [.mixWithOthers])
            try session.setActive(true)

            let engine = AVAudioEngine()
            let player = AVAudioPlayerNode()
            engine.attach(player)

            let outputFormat = engine.outputNode.outputFormat(forBus: 0)
            let sampleRate = outputFormat.sampleRate > 0 ? outputFormat.sampleRate : 44100
            let channels: AVAudioChannelCount = outputFormat.channelCount > 0 ? min(outputFormat.channelCount, 2) : 2
            guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels) else {
                return
            }
            engine.connect(player, to: engine.mainMixerNode, format: format)

            let frames = AVAudioFrameCount(sampleRate)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames) else { return }
            buffer.frameLength = frames
            // 标准格式为 Float32，确保缓冲区填零，避免播出噪声
            guard let data = buffer.floatChannelData else { return }
            for ch in 0..<Int(format.channelCount) {
                data[ch].initialize(repeating: 0, count: Int(frames))
            }
            player.scheduleBuffer(buffer, at: nil, options: [.loops], completionHandler: nil)
            engine.prepare()
            try engine.start()
            player.play()

            self.engine = engine
            self.player = player
            self.buffer = buffer
            self.isActive = true
        } catch {
            isActive = false
            engine?.stop()
            player?.stop()
            engine = nil
            player = nil
            buffer = nil
        }
    }

    func stop() {
        guard isActive || engine != nil else { return }
        player?.stop()
        engine?.stop()
        engine = nil
        player = nil
        buffer = nil
        isActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: [.notifyOthersOnDeactivation])
    }
}
