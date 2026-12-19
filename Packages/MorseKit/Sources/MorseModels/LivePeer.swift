import CoreImage
import Foundation
import MorseContext
@preconcurrency import WebRTC

@MainActor
protocol LiveMedia: AnyObject {
    var receive: ((Data?) -> Void)? { get set }
    var disconnected: Bool { get }
    func offer() async throws -> String
    func accept(_ sdp: String) async throws
    func unmute()
    func share(_ image: CGImage) throws
    func send(_ data: Data) throws
    func close(_ model: LiveModel)
}

/// One peer per call. The only video source is Morse's filtered display capture.
/// No camera, signaling proxy, external ICE servers, or reconnect on disconnect.
@MainActor
final class LivePeer: NSObject, LiveMedia, RTCDataChannelDelegate {
    private static let initialized = {
        RTCSetMinDebugLogLevel(.none)
        return RTCInitializeSSL()
    }()
    private let factory: RTCPeerConnectionFactory
    private let peer: RTCPeerConnection
    private let audio: RTCAudioTrack
    private let video: RTCVideoSource
    private let capturer: RTCVideoCapturer
    private let channel: RTCDataChannel
    private let renderer = CIContext(options: [.cacheIntermediates: false])
    private var closed = false
    var receive: ((Data?) -> Void)?

    init(model: LiveModel) throws {
        guard Self.initialized else { throw LiveFailure.connection }
        let factory = RTCPeerConnectionFactory(
            encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory())
        self.factory = factory
        let config = RTCConfiguration()
        config.sdpSemantics = .unifiedPlan
        let constraints = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil)
        guard let peer = factory.peerConnection(with: config, constraints: constraints, delegate: nil) else {
            throw LiveFailure.connection
        }
        self.peer = peer
        audio = factory.audioTrack(withTrackId: "microphone")
        audio.isEnabled = false
        video = factory.videoSource()
        capturer = RTCVideoCapturer(delegate: video)
        let track = factory.videoTrack(with: video, trackId: "display")
        let send = RTCRtpTransceiverInit()
        send.direction = .sendOnly
        guard peer.add(audio, streamIds: ["morse"]) != nil,
            peer.addTransceiver(with: track, init: send) != nil,
            let channel = peer.dataChannel(forLabel: model.channel, configuration: RTCDataChannelConfiguration())
        else {
            peer.close()
            throw LiveFailure.connection
        }
        self.channel = channel
        super.init()
        channel.delegate = self
    }

    func offer() async throws -> String {
        try await peer.setLocalDescription()
        while peer.iceGatheringState != .complete {
            try await Task.sleep(for: .milliseconds(50))
        }
        try Task.checkCancellation()
        guard let sdp = peer.localDescription?.sdp, sdp.contains("H264") else { throw LiveFailure.connection }
        return sdp
    }

    func accept(_ sdp: String) async throws {
        try Task.checkCancellation()
        try await peer.setRemoteDescription(RTCSessionDescription(type: .answer, sdp: sdp))
    }

    var disconnected: Bool {
        switch peer.connectionState {
        case .disconnected, .failed, .closed: true
        default: false
        }
    }

    func unmute() { if !closed { audio.isEnabled = true } }

    func share(_ image: CGImage) throws {
        guard !closed else { return }
        var pixelBuffer: CVPixelBuffer?
        let result = CVPixelBufferCreate(
            nil, image.width, image.height, kCVPixelFormatType_32BGRA,
            [kCVPixelBufferIOSurfacePropertiesKey: [:] as NSDictionary] as CFDictionary, &pixelBuffer)
        guard result == kCVReturnSuccess, let pixelBuffer else { throw LiveFailure.capture }
        renderer.render(CIImage(cgImage: image), to: pixelBuffer)
        let frame = RTCVideoFrame(
            buffer: RTCCVPixelBuffer(pixelBuffer: pixelBuffer), rotation: ._0,
            timeStampNs: Int64(DispatchTime.now().uptimeNanoseconds))
        video.capturer(capturer, didCapture: frame)
    }

    func send(_ data: Data) throws {
        guard channel.readyState == .open, channel.sendData(RTCDataBuffer(data: data, isBinary: false))
        else { throw LiveFailure.connection }
    }

    func close(_ model: LiveModel) {
        guard !closed else { return }
        closed = true
        receive = nil
        channel.delegate = nil
        audio.isEnabled = false
        try? send(Data(model.close.utf8))
        channel.close()
        peer.close()
    }

    nonisolated func dataChannelDidChangeState(_ dataChannel: RTCDataChannel) {
        guard dataChannel.readyState == .closed || dataChannel.readyState == .closing else { return }
        Task { @MainActor [weak self] in self?.receive?(nil) }
    }

    nonisolated func dataChannel(_ dataChannel: RTCDataChannel, didReceiveMessageWith buffer: RTCDataBuffer) {
        let data = buffer.data
        Task { @MainActor [weak self] in self?.receive?(data) }
    }
}
