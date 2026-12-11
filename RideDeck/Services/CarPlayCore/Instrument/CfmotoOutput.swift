import CoreImage
import Foundation
import VideoToolbox

/// 春风仪表投屏输出：把 CarPlay 的 H.264 解回像素，缩放成仪表尺寸重新编码，
/// 再按仪表逐帧请求（PXC 协议，10920/10921/10922）送过去。
/// 握手、身份、SN 校验、媒体配置全部由 PxcConnection 负责。
final class CfmotoOutput {
    private let queue: DispatchQueue
    private let sessionLock = NSLock()
    private var session: Session?

    init(name: String = "cfmoto") {
        queue = DispatchQueue(label: "CarWithin.\(name)", qos: .userInitiated)
    }

    deinit { stop() }

    func start(localAddress: String, targetAddress: String, phone: TailingPhoneInfo, profile: CfmotoProfile,
               onState: @escaping (String) -> Void, onLog: @escaping (String) -> Void,
               requestKeyframe: @escaping () -> Void,
               onLink: @escaping (Bool) -> Void,
               onMediaSize: @escaping (Int, Int) -> Void,
               onConnectionFailed: @escaping () -> Void,
               onKeyEvent: @escaping (HandlebarKeyEvent) -> Void,
               onRawFrame: @escaping (String) -> Void = { _ in },
               readoutOverlay: LargeReadoutOverlay? = nil) {
        stop()
        let next = Session(queue: queue, localAddress: localAddress, targetAddress: targetAddress,
                           phone: phone, profile: profile,
                           onState: onState, onLog: onLog, requestKeyframe: requestKeyframe,
                           onLink: onLink, onMediaSize: onMediaSize, onConnectionFailed: onConnectionFailed,
                           onKeyEvent: onKeyEvent, onRawFrame: onRawFrame,
                           readoutOverlay: readoutOverlay)
        sessionLock.lock()
        session = next
        sessionLock.unlock()
        next.start()
    }

    func append(_ data: Data, codec: VideoCodec, keyframe: Bool) {
        guard codec == .h264 else { return }
        sessionLock.lock()
        let current = session
        sessionLock.unlock()
        current?.append(data, keyframe: keyframe)
    }

    func stop() {
        sessionLock.lock()
        guard let previous = session else { sessionLock.unlock(); return }
        session = nil
        sessionLock.unlock()
        previous.cancel()
        queue.async { previous.close() }
    }

    private final class Session: @unchecked Sendable {
        private struct FrameLayout: Equatable {
            let presentation: DashboardPresentation
            let source: CGSize
            let picture: CGRect?
        }

        private struct EncodedPicture {
            let frame: H264EncodedFrame
            let layout: FrameLayout
            let sourceAge: TimeInterval
        }

        let queue: DispatchQueue
        let profile: CfmotoProfile
        let readoutOverlay: LargeReadoutOverlay?
        let onState: (String) -> Void
        let onLog: (String) -> Void
        let requestKeyframe: () -> Void
        let onLink: (Bool) -> Void
        let onMediaSize: (Int, Int) -> Void
        let onConnectionFailed: () -> Void
        private let lock = NSLock()
        private var cancelled = false
        private var acceptingFrames = true
        private var queued = 0
        private var queuedBytes = 0
        /// ~300ms of input at the negotiated bitrate, clamped to 1–6MB. Recomputed on handshake.
        private var maximumQueuedBytes = 4 * 1024 * 1024
        /// ~250ms of frames at the profile FPS; avoids early skipping on high-resolution software decode.
        private var maximumQueuedFrames = 6
        private var skipping = false
        private var decoded: CVPixelBuffer?
        private var decodeError: Error?
        private var encoded: Result<H264EncodedFrame, Error>?

        private var encodeWidth: Int
        private var encodeHeight: Int
        private var bitrate: Int
        private let connection: PxcConnection
        private var decoder: TailingH264Decoder?
        private var encoder: H264Encoder?
        private var parameters = VideoParameterSets(codec: .h264)
        private var waitingForIDR = true
        private var latest: CVPixelBuffer?
        private var latestDecodedAt: TimeInterval = 0
        private lazy var compositor = AdaptiveCompositor()
        private var lastKeyframe = -Double.infinity
        private var lastCodecFailure = -Double.infinity
        private var status = ""

        init(queue: DispatchQueue, localAddress: String, targetAddress: String, phone: TailingPhoneInfo,
             profile: CfmotoProfile, onState: @escaping (String) -> Void, onLog: @escaping (String) -> Void,
             requestKeyframe: @escaping () -> Void, onLink: @escaping (Bool) -> Void,
             onMediaSize: @escaping (Int, Int) -> Void,
             onConnectionFailed: @escaping () -> Void,
             onKeyEvent: @escaping (HandlebarKeyEvent) -> Void,
             onRawFrame: @escaping (String) -> Void,
             readoutOverlay: LargeReadoutOverlay?) {
            self.queue = queue
            self.profile = profile
            self.readoutOverlay = readoutOverlay
            self.encodeWidth = profile.pxcWidth
            self.encodeHeight = profile.pxcHeight
            self.bitrate = profile.bitrate
            self.connection = PxcConnection(localIP: localAddress, targetIP: targetAddress,
                                            phone: phone, dashboard: profile.label,
                                            identityProvider: profile.pxcVariant == .ns150la ? NS150LAIdentity.load : TailingIdentity.load,
                                            discoversEasyConn: profile.discoversEasyConn, variant: profile.pxcVariant,
                                            packageOverride: profile.packageOverride, log: onLog,
                                            onControlEvent: { request in
                                                onKeyEvent(HandlebarKeyEvent(command: request.command,
                                                                             identifier: request.identifier,
                                                                             payload: request.payload))
                                            },
                                            onAuxiliaryEvent: { request in
                                                onKeyEvent(HandlebarKeyEvent(
                                                    command: UInt32(0x8000_0000) | UInt32(request.command),
                                                    identifier: request.token,
                                                    payload: request.payload))
                                            },
                                            onRawFrame: onRawFrame)
            self.onState = onState
            self.onLog = onLog
            self.requestKeyframe = requestKeyframe
            self.onLink = onLink
            self.onMediaSize = onMediaSize
            self.onConnectionFailed = onConnectionFailed
        }

        func start() {
            report("正在连接\(profile.label)仪表…")
            DispatchQueue.global(qos: .userInitiated).async { [self] in
                do {
                    try connection.start()
                    guard active else { return }
                    let size = connection.mediaSize
                    queue.sync {
                        self.encodeWidth = size.width
                        self.encodeHeight = size.height
                        let rate = CfmotoProfile.bitrate(for: size.width, height: size.height)
                        self.bitrate = rate
                        // 300ms of input bytes; 1–6MB keeps memory bounded even at 12Mbps.
                        let windowBytes = rate / 8 * 3 / 10
                        self.maximumQueuedBytes = max(1024 * 1024, min(6 * 1024 * 1024, windowBytes))
                        // ~250ms of frames; higher-resolution software decode needs a little more slack.
                        self.maximumQueuedFrames = max(6, min(12, profile.fps / 4))
                    }
                    onLink(true)
                    profile.saveNegotiatedDisplaySize(width: size.width, height: size.height)
                    onMediaSize(size.width, size.height)
                    report("仪表已连接，等待 CarPlay 画面…")
                    var deliveredLayout: FrameLayout?
                    var loggedLayout: FrameLayout?
                    var lastLayoutLog = -Double.infinity
                    var nextFrame = ProcessInfo.processInfo.systemUptime
                    let emptyReplies = profile.pxcVariant.respondsToEveryPull
                    let fps = profile.discoversEasyConn ? min(profile.fps, size.fps) : profile.fps
                    let interval = 1 / Double(fps)
                    let liveStatus = "正在投屏 · \(size.width)×\(size.height) · H.264"
                    while active {
                        try connection.checkHealth()
                        let ready = queue.sync { latest != nil }
                        let remaining = nextFrame - ProcessInfo.processInfo.systemUptime
                        if emptyReplies {
                            guard try connection.waitForH264Request() else { continue }
                            if ready, profile.pxcVariant == .ns150gx25 {
                                // This firmware pulls the next frame only after the reply. Keep its pull open until the frame interval.
                                while active {
                                    let delay = nextFrame - ProcessInfo.processInfo.systemUptime
                                    if delay <= 0 { break }
                                    Thread.sleep(forTimeInterval: min(delay, 0.02))
                                }
                            } else if !ready || nextFrame > ProcessInfo.processInfo.systemUptime {
                                try connection.sendEmptyFrame()
                                continue
                            }
                        } else {
                            if !ready || remaining > 0 {
                                Thread.sleep(forTimeInterval: ready ? min(remaining, 0.04) : 0.05)
                                continue
                            }
                            guard try connection.waitForH264Request() else {
                                report("等待仪表拉帧 · 链路保持中")
                                continue
                            }
                        }
                        nextFrame = ProcessInfo.processInfo.systemUptime + interval
                        guard active else { break }
                        var result = queue.sync { () -> EncodedPicture? in
                            guard active, let image = latest else { return nil }
                            return encode(image, at: ProcessInfo.processInfo.systemUptime, after: deliveredLayout)
                        }
                        if result == nil {
                            if emptyReplies { try connection.sendEmptyFrame(); continue }
                            // 仪表已拉帧：保留请求，等一帧可编码画面并用关键帧补上。
                            for _ in 0..<20 where active && result == nil {
                                Thread.sleep(forTimeInterval: 0.05)
                                result = queue.sync {
                                    guard let image = latest else { return nil }
                                    return encode(image, at: ProcessInfo.processInfo.systemUptime,
                                                  after: deliveredLayout, forceKeyframe: true)
                                }
                            }
                        }
                        guard let result else { throw TailingError.timeout("等待 H.264 编码画面") }
                        guard try connection.sendH264(result.frame.data, keyframe: result.frame.isKeyframe) else { continue }
                        let now = ProcessInfo.processInfo.systemUptime
                        if loggedLayout != result.layout, now - lastLayoutLog >= 0.5 {
                            loggedLayout = result.layout
                            lastLayoutLog = now
                            let source = result.layout.source
                            let picture = result.layout.picture.map { rect in
                                "\(Int(rect.width.rounded()))×\(Int(rect.height.rounded())) 偏移 \(Int(rect.minX.rounded())),\(Int(rect.minY.rounded()))"
                            } ?? "无（全屏皮肤）"
                            onLog("\(profile.label) 已发送 \(result.layout.presentation.logTitle)：" +
                                  "源 \(Int(source.width))×\(Int(source.height)) → 仪表 \(size.width)×\(size.height)@\(fps)，视频区 \(picture)，" +
                                  "关键帧=\(result.frame.isKeyframe)，源帧距解码 \(Int(result.sourceAge * 1000))ms")
                        }
                        deliveredLayout = result.layout
                        report(liveStatus)
                    }
                } catch {
                    if active {
                        onLog("\(profile.label)输出失败：\(error.localizedDescription)")
                        report("\(profile.label)连接失败：\(error.localizedDescription)")
                        onLink(false)
                        onConnectionFailed()
                    }
                }
                connection.close()
                queue.async { [self] in close() }
            }
        }

        private var active: Bool { lock.withLock { !cancelled } }

        func cancel() { lock.withLock { cancelled = true }; connection.close() }

        func append(_ data: Data, keyframe: Bool) {
            let (accepted, needsKeyframe) = lock.withLock {
                guard !cancelled, acceptingFrames else { return (false, false) }
                if queued >= maximumQueuedFrames || queuedBytes + data.count > maximumQueuedBytes {
                    let request = !skipping || queuedBytes > maximumQueuedBytes / 2
                    skipping = true
                    return (false, request)
                }
                guard !skipping || keyframe else { return (false, false) }
                skipping = false
                queued += 1
                queuedBytes += data.count
                return (true, false)
            }
            if needsKeyframe { requestKeyframe() }
            guard accepted else { return }
            queue.async { [self] in
                defer { lock.withLock { queued -= 1; queuedBytes = max(0, queuedBytes - data.count) } }
                guard lock.withLock({ !cancelled && acceptingFrames }) else { return }
                autoreleasepool { decode(data, keyframe: keyframe) }
            }
        }

        private func decode(_ data: Data, keyframe: Bool) {
            do {
                var picture: [Data] = []
                for unit in try AnnexB.units(in: data) {
                    if VideoCodec.h264.parameterSet(unit) != nil {
                        if parameters.absorb(unit) { waitingForIDR = true }
                    } else { picture.append(unit) }
                }
                if waitingForIDR {
                    guard parameters.isComplete, keyframe, !picture.isEmpty else { return }
                    guard ProcessInfo.processInfo.systemUptime - lastCodecFailure >= 0.5 else {
                        requestKeyframe()
                        return
                    }
                    decoder?.invalidate()
                    decoder = try TailingH264Decoder(configuration: parameters.decoderConfigurationRecord(),
                        output: { [weak self] image in
                            guard let self else { return }
                            self.lock.withLock { self.decoded = image }
                        }, failure: { [weak self] error in
                            guard let self else { return }
                            self.lock.withLock { self.decodeError = error }
                        })
                    waitingForIDR = false
                }
                guard let decoder, !picture.isEmpty else { return }
                try decoder.decode(AnnexB.lengthPrefixed(picture),
                    presentationTimeMicroseconds: Int64(ProcessInfo.processInfo.systemUptime * 1_000_000), isKeyframe: keyframe)
                decoder.waitForFrames()
                let (image, error) = lock.withLock {
                    defer { decoded = nil; decodeError = nil }
                    return (decoded, decodeError)
                }
                if let error { throw error }
                if let image {
                    latest = image
                    latestDecodedAt = ProcessInfo.processInfo.systemUptime
                }
            } catch {
                decoder?.invalidate()
                decoder = nil
                lock.withLock { decoded = nil; decodeError = nil }
                waitingForIDR = true
                logCodecFailure("解码", error)
                requestKeyframe()
            }
        }

        private func encode(_ image: CVPixelBuffer, at now: Double, after deliveredLayout: FrameLayout?,
                            forceKeyframe: Bool = false) -> EncodedPicture? {
            autoreleasepool {
                do {
                    if encoder == nil {
                        guard now - lastCodecFailure >= 0.5 else { return nil }
                        encoder = try H264Encoder(width: encodeWidth, height: encodeHeight,
                                                  fps: profile.fps, bitrate: bitrate) { [weak self] result in
                            guard let self else { return }
                            self.lock.withLock { self.encoded = result }
                        }
                        lastKeyframe = -.infinity
                    }
                    guard let encoder else { return nil }
                    let stamp = CMTime(seconds: now, preferredTimescale: 1_000_000)
                    let (buffer, layout) = try fittedImage(image)
                    // A new presentation is sent with a refresh point, not just deltas of the old layout.
                    try encoder.encode(buffer, presentationTime: stamp,
                                       forceKeyframe: forceKeyframe || deliveredLayout != layout || lastKeyframe == -.infinity)
                    encoder.complete()
                    let result = lock.withLock {
                        defer { encoded = nil }
                        return encoded
                    }
                    guard let frame = try result?.get() else { return nil }
                    if frame.isKeyframe { lastKeyframe = now }
                    return EncodedPicture(frame: frame, layout: layout, sourceAge: max(0, now - latestDecodedAt))
                } catch H264EncoderError.frameDropped {
                    return nil
                } catch {
                    encoder?.invalidate()
                    encoder = nil
                    lastKeyframe = -.infinity
                    lock.withLock { encoded = nil }
                    logCodecFailure("编码", error)
                    return nil
                }
            }
        }

        private func fittedImage(_ image: CVPixelBuffer) throws -> (CVPixelBuffer, FrameLayout) {
            let width = encodeWidth, height = encodeHeight
            let sourceWidth = CVPixelBufferGetWidth(image), sourceHeight = CVPixelBufferGetHeight(image)
            let source = CGSize(width: sourceWidth, height: sourceHeight)
            let bounds = CGRect(x: 0, y: 0, width: width, height: height)
            let sample = readoutOverlay?.snapshot()
            let calibration = LeanCalibrationInstrumentOverlay.shared.snapshot()
            if calibration == nil, sample?.model == nil, sourceWidth == width, sourceHeight == height {
                return (image, FrameLayout(presentation: .off, source: source, picture: bounds))
            }
            var buffer: CVPixelBuffer?
            let status = CVPixelBufferCreate(kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA,
                                             [kCVPixelBufferIOSurfacePropertiesKey: [:]] as CFDictionary, &buffer)
            guard status == kCVReturnSuccess, let buffer else {
                throw ConfigurationError("无法分配\(profile.label)缩放画面（\(status)）")
            }
            let scene = LargeReadoutOverlay.compose(CIImage(cvPixelBuffer: image), in: bounds, overlay: readoutOverlay, sample: sample)
            let canvas = calibration?.composited(over: scene.image, in: bounds) ?? scene.image
            compositor.context.render(canvas, to: buffer, bounds: bounds, colorSpace: CGColorSpaceCreateDeviceRGB())
            return (buffer, FrameLayout(presentation: scene.presentation, source: source, picture: scene.picture))
        }

        private func logCodecFailure(_ stage: String, _ error: Error) {
            let now = ProcessInfo.processInfo.systemUptime
            if now - lastCodecFailure > 4 { onLog("\(profile.label)\(stage)恢复：\(error.localizedDescription)") }
            lastCodecFailure = now
        }

        private func report(_ message: String) {
            guard active, message != status else { return }
            status = message
            DispatchQueue.main.async { [weak self] in
                guard let self, self.active else { return }
                self.onState(message)
            }
        }

        func close() {
            lock.withLock { acceptingFrames = false }
            connection.close()
            decoder?.invalidate()
            decoder = nil
            encoder?.invalidate()
            encoder = nil
            latest = nil
        }
    }
}
