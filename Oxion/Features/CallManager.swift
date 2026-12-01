import SwiftUI
import UIKit
import AVFoundation
import CallKit
import PushKit
import Intents
import WebRTC

// MARK: - Звонки OXION: WebRTC + интеграция с iOS (CallKit)
// Сигналинг — через сервер (/api/calls): звонящий кладёт offer, принимающий — answer, оба опрашивают состояние.
// С интеграцией: системный экран звонка, экран блокировки, общая история вызовов «Телефона».
// Без интеграции: всё только внутри OXION.

@MainActor
@Observable
final class CallManager: NSObject {
    static let shared = CallManager()

    enum Phase: Equatable { case idle, outgoing, incoming, connecting, active, ended }

    struct Peer { var id: Int?; var name: String; var photo: String? }

    // состояние для экрана
    private(set) var phase: Phase = .idle { didSet { CallWindow.refresh() } }
    private(set) var status = ""
    private(set) var peer = Peer(id: nil, name: "", photo: nil)
    private(set) var video = false
    private(set) var onAt: Date?
    var muted = false { didSet { rtc?.setMuted(muted) } }
    var speaker = false { didSet { applySpeaker() } }
    var cameraOn = true { didSet { rtc?.setCamera(cameraOn) } }
    var frontCamera = true
    /// экран звонка развёрнут (иначе — плашка «вернуться к звонку»)
    var expanded = false { didSet { CallWindow.refresh() } }
    private(set) var remoteVideo: RTCVideoTrack?
    private(set) var localVideo: RTCVideoTrack?

    /// «Интеграция со звонками iOS»
    var integration: Bool {
        didSet {
            UserDefaults.standard.set(integration, forKey: "calls.ios")
            provider.configuration = Self.config(recents: integration)
        }
    }

    private var callId: String?
    private var chatId: Int?
    private var uuid: UUID?
    private var usingCallKit = false
    private var rtc: CallRTC?
    private var poll: Task<Void, Never>?
    private var ringPoll: Task<Void, Never>?
    private var evAfter = 0
    private var answerSet = false
    private var handled = Set<String>()
    private var voip: PKPushRegistry?
    static var voipToken: String?

    private let provider: CXProvider
    private let controller = CXCallController()

    private override init() {
        let on = UserDefaults.standard.object(forKey: "calls.ios") as? Bool ?? true
        integration = on
        provider = CXProvider(configuration: Self.config(recents: on))
        super.init()
        provider.setDelegate(self, queue: nil)
        RTCInitializeSSL()
    }

    private static func config(recents: Bool) -> CXProviderConfiguration {
        let c = CXProviderConfiguration()
        c.supportsVideo = true
        c.maximumCallGroups = 1
        c.maximumCallsPerCallGroup = 1
        c.supportedHandleTypes = [.generic]
        c.includesCallsInRecents = recents
        c.iconTemplateImageData = UIImage(systemName: "flame.fill")?
            .withConfiguration(UIImage.SymbolConfiguration(pointSize: 40, weight: .bold)).pngData()
        return c
    }

    var busy: Bool { phase != .idle && phase != .ended }

    // MARK: запуск

    /// Вызывается после входа: VoIP-пуши и опрос входящих
    func start() {
        if voip == nil {
            let r = PKPushRegistry(queue: .main)
            r.delegate = self
            r.desiredPushTypes = [.voIP]
            voip = r
        }
        startRingPolling()
    }

    func startRingPolling() {
        ringPoll?.cancel()
        ringPoll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.checkRing()
                try? await Task.sleep(for: .seconds(3))
            }
        }
    }

    func stopRingPolling() { ringPoll?.cancel(); ringPoll = nil }

    private struct RingResp: Decodable {
        struct From: Decodable { let id: Int?; let name: String?; let photo: String? }
        struct C: Decodable { let id: String; let video: Bool?; let chatId: Int?; let from: From? }
        let call: C?
    }

    private func checkRing() async {
        guard API.token != nil, !busy else { return }
        guard let r: RingResp = try? await API.call("/calls/ring"), let c = r.call, !handled.contains(c.id) else { return }
        incoming(id: c.id, chatId: c.chatId, video: c.video ?? false,
                 peer: Peer(id: c.from?.id, name: c.from?.name ?? "Пользователь", photo: c.from?.photo))
    }

    // MARK: исходящий

    func call(chatId: Int, name: String, photo: String?, peerId: Int? = nil, video: Bool) {
        guard !busy else { expanded = true; return }
        reset()
        self.chatId = chatId
        self.video = video
        self.cameraOn = video
        self.speaker = video
        self.peer = Peer(id: peerId, name: name, photo: photo)
        phase = .outgoing
        status = "Соединение…"
        expanded = true
        let id = UUID()
        uuid = id
        if integration {
            usingCallKit = true
            let h = CXHandle(type: .generic, value: "\(chatId)")
            let a = CXStartCallAction(call: id, handle: h)
            a.isVideo = video
            a.contactIdentifier = name
            controller.request(CXTransaction(action: a)) { [weak self] err in
                Task { @MainActor in
                    guard let self else { return }
                    if err != nil { self.usingCallKit = false; await self.placeCall() }
                    else {
                        let u = CXCallUpdate()
                        u.remoteHandle = h
                        u.localizedCallerName = name
                        u.hasVideo = video
                        self.provider.reportCall(with: id, updated: u)
                    }
                }
            }
        } else {
            configureAudioManually()
            Task { await placeCall() }
        }
    }

    private struct Cfg: Decodable {
        struct Ice: Decodable {
            let urls: StrOrArr
            let username: String?
            let credential: String?
        }
        let ice: [Ice]
    }
    struct StrOrArr: Decodable {
        let list: [String]
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let s = try? c.decode(String.self) { list = [s] } else { list = (try? c.decode([String].self)) ?? [] }
        }
    }
    private struct NewCall: Decodable { let id: String; let state: String }

    private func iceServers() async -> [RTCIceServer] {
        guard let c: Cfg = try? await API.call("/calls/cfg") else {
            return [RTCIceServer(urlStrings: ["stun:stun.l.google.com:19302"])]
        }
        return c.ice.map { RTCIceServer(urlStrings: $0.urls.list, username: $0.username, credential: $0.credential) }
    }

    private func placeCall() async {
        guard let chatId else { return }
        CrashReporter.mark("call.place")
        if !(await Self.askMedia(video: video)) { fail("Нет доступа к микрофону"); return }
        let r = CallRTC(ice: await iceServers(), video: video)
        rtc = r
        bindRTC(r)
        do {
            let offer = try await r.makeOffer()
            let n: NewCall = try await API.call("/calls", method: "POST", body: ["chat_id": chatId, "video": video, "offer": offer])
            callId = n.id
            handled.insert(n.id)
            if n.state == "busy" { fail("Абонент занят"); return }
            status = "Вызов…"
            if usingCallKit, let uuid { provider.reportOutgoingCall(with: uuid, startedConnectingAt: Date()) }
            startPolling()
        } catch { fail(error.localizedDescription) }
    }

    // MARK: входящий

    func incoming(id: String, chatId: Int?, video: Bool, peer: Peer, fromPush: Bool = false, completion: (() -> Void)? = nil) {
        if busy || handled.contains(id) {
            // iOS требует сообщить о звонке на каждый VoIP-пуш — сразу завершаем лишний
            if fromPush {
                let u = UUID()
                let up = CXCallUpdate(); up.localizedCallerName = peer.name
                provider.reportNewIncomingCall(with: u, update: up) { _ in
                    self.provider.reportCall(with: u, endedAt: nil, reason: .answeredElsewhere)
                    completion?()
                }
            } else { completion?() }
            return
        }
        reset()
        handled.insert(id)
        callId = id
        self.chatId = chatId
        self.video = video
        self.cameraOn = video
        self.speaker = video
        self.peer = peer
        phase = .incoming
        status = video ? "Входящий видеозвонок" : "Входящий звонок"
        let u = UUID()
        uuid = u
        startPolling()
        if integration || fromPush {
            usingCallKit = true
            let up = CXCallUpdate()
            up.remoteHandle = CXHandle(type: .generic, value: "\(chatId ?? 0)")
            up.localizedCallerName = peer.name
            up.hasVideo = video
            up.supportsHolding = false
            up.supportsGrouping = false
            up.supportsUngrouping = false
            up.supportsDTMF = false
            provider.reportNewIncomingCall(with: u, update: up) { [weak self] err in
                Task { @MainActor in
                    if err != nil { self?.usingCallKit = false; self?.expanded = true }
                    completion?()
                }
            }
        } else {
            expanded = true
            Haptic.tap(.heavy)
            completion?()
        }
    }

    /// «Принять» (из экрана OXION или системного)
    func accept() {
        guard phase == .incoming else { return }
        if usingCallKit, let uuid {
            controller.request(CXTransaction(action: CXAnswerCallAction(call: uuid))) { _ in }
        } else {
            configureAudioManually()
            Task { await answerCall() }
        }
    }

    private struct CallState: Decodable {
        struct Ev: Decodable { let id: Int; let kind: String }
        let id: String
        let state: String
        let video: Bool?
        let mine: Bool?
        let onAt: Double?
        let offer: String?
        let answer: String?
        let ev: [Ev]?
    }

    @discardableResult
    private func answerCall() async -> Bool {
        guard let callId else { return false }
        CrashReporter.mark("call.answer")
        phase = .connecting
        status = "Соединение…"
        expanded = true
        if !(await Self.askMedia(video: video)) { fail("Нет доступа к микрофону"); return false }
        do {
            let st: CallState = try await API.call("/calls/\(callId)")
            guard st.state == "ring", let offer = st.offer else { fail("Звонок уже завершён"); return false }
            let r = CallRTC(ice: await iceServers(), video: video)
            rtc = r
            bindRTC(r)
            let ans = try await r.accept(offer: offer)
            let _: OK = try await API.call("/calls/\(callId)/answer", method: "POST", body: ["answer": ans])
            return true
        } catch { fail(error.localizedDescription); return false }
    }

    // MARK: завершение

    func hangUp() {
        if usingCallKit, let uuid, phase != .ended {
            controller.request(CXTransaction(action: CXEndCallAction(call: uuid))) { [weak self] err in
                if err != nil { Task { @MainActor in await self?.endCall(remote: false) } }
            }
        } else {
            Task { await endCall(remote: false) }
        }
    }

    private func endCall(remote: Bool, reason: String? = nil) async {
        guard phase != .idle else { return }
        let id = callId
        poll?.cancel(); poll = nil
        rtc?.close(); rtc = nil
        remoteVideo = nil; localVideo = nil
        if !remote, let id { let _: OK? = try? await API.call("/calls/\(id)/end", method: "POST") }
        if !usingCallKit { try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation) }
        phase = .ended
        status = reason ?? (onAt != nil ? "Звонок завершён" : "Звонок отменён")
        try? await Task.sleep(for: .seconds(1.2))
        if phase == .ended {
            phase = .idle
            expanded = false
            CallWindow.refresh()
        }
    }

    private func remoteEnded(_ state: String) {
        let reason: CXCallEndedReason
        let text: String
        switch state {
        case "declined": reason = .remoteEnded; text = "Звонок отклонён"
        case "busy": reason = .unanswered; text = "Абонент занят"
        case "missed": reason = .unanswered; text = phase == .incoming ? "Пропущенный звонок" : "Нет ответа"
        default: reason = .remoteEnded; text = "Звонок завершён"
        }
        if usingCallKit, let uuid { provider.reportCall(with: uuid, endedAt: Date(), reason: reason) }
        Task { await endCall(remote: true, reason: text) }
    }

    private func fail(_ msg: String) {
        if usingCallKit, let uuid { provider.reportCall(with: uuid, endedAt: Date(), reason: .failed) }
        Task { await endCall(remote: false, reason: msg) }
    }

    private func reset() {
        poll?.cancel(); poll = nil
        rtc?.close(); rtc = nil
        callId = nil; chatId = nil; uuid = nil
        onAt = nil; evAfter = 0; answerSet = false
        usingCallKit = false
        muted = false
        remoteVideo = nil; localVideo = nil
    }

    // MARK: опрос состояния

    private func startPolling() {
        poll?.cancel()
        poll = Task { [weak self] in
            while !Task.isCancelled {
                await self?.tick()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    private func tick() async {
        guard let callId, phase != .ended, phase != .idle else { return }
        guard let st: CallState = try? await API.call("/calls/\(callId)", query: ["ev": "\(evAfter)"]) else { return }
        if let last = st.ev?.last?.id { evAfter = last }
        switch st.state {
        case "ring":
            break
        case "on":
            if st.mine == true, !answerSet, let a = st.answer {
                answerSet = true
                try? await rtc?.setAnswer(a)
            }
            if onAt == nil {
                onAt = st.onAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? Date()
                if phase == .incoming {
                    // ответили на другом устройстве
                    remoteEnded("end"); return
                }
                if phase == .outgoing { phase = .connecting; status = "Соединение…" }
            }
        default:
            remoteEnded(st.state)
        }
    }

    private func bindRTC(_ r: CallRTC) {
        localVideo = r.localVideoTrack
        r.onRemoteVideo = { [weak self] t in Task { @MainActor in self?.remoteVideo = t } }
        r.onState = { [weak self] s in
            Task { @MainActor in
                guard let self else { return }
                switch s {
                case .connected, .completed:
                    if self.phase != .active {
                        self.phase = .active
                        self.status = ""
                        if self.onAt == nil { self.onAt = Date() }
                        Haptic.success()
                        if self.usingCallKit, let u = self.uuid, self.callIsOutgoing {
                            self.provider.reportOutgoingCall(with: u, connectedAt: Date())
                        }
                        self.applySpeaker()
                    }
                case .disconnected:
                    if self.phase == .active { self.status = "Переподключение…" }
                case .failed:
                    self.fail("Не удалось соединиться — проверьте интернет")
                default: break
                }
            }
        }
    }

    private var callIsOutgoing: Bool { handledOutgoing }
    private var handledOutgoing: Bool { rtc?.isCaller ?? false }

    // MARK: звук

    private func configureAudioManually() {
        let s = AVAudioSession.sharedInstance()
        try? s.setCategory(.playAndRecord, mode: video ? .videoChat : .voiceChat, options: [.allowBluetooth, .allowBluetoothA2DP])
        try? s.setActive(true)
        RTCAudioSession.sharedInstance().useManualAudio = false
    }

    private func applySpeaker() {
        try? AVAudioSession.sharedInstance().overrideOutputAudioPort(speaker ? .speaker : .none)
    }

    func flipCamera() {
        frontCamera.toggle()
        rtc?.switchCamera(front: frontCamera)
    }

    static func askMedia(video: Bool) async -> Bool {
        let mic = await AVAudioApplication.requestRecordPermission()
        if video { _ = await AVCaptureDevice.requestAccess(for: .video) }
        return mic
    }

    /// звонок из «Недавних» приложения «Телефон»
    func handle(activity: NSUserActivity) {
        guard let intent = activity.interaction?.intent as? INStartCallIntent,
              let v = intent.contacts?.first?.personHandle?.value, let id = Int(v) else { return }
        let name = intent.contacts?.first?.displayName ?? "Звонок"
        call(chatId: id, name: name, photo: nil, video: intent.callCapability == .videoCall)
    }
}

// MARK: - CallKit

extension CallManager: CXProviderDelegate {
    nonisolated func providerDidReset(_ provider: CXProvider) {
        Task { @MainActor in await self.endCall(remote: true) }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXStartCallAction) {
        Task { @MainActor in
            RTCAudioSession.sharedInstance().useManualAudio = true
            RTCAudioSession.sharedInstance().isAudioEnabled = false
            action.fulfill()
            await self.placeCall()
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXAnswerCallAction) {
        Task { @MainActor in
            RTCAudioSession.sharedInstance().useManualAudio = true
            RTCAudioSession.sharedInstance().isAudioEnabled = false
            let ok = await self.answerCall()
            if ok { action.fulfill() } else { action.fail() }
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXEndCallAction) {
        Task { @MainActor in
            action.fulfill()
            await self.endCall(remote: false)
        }
    }

    nonisolated func provider(_ provider: CXProvider, perform action: CXSetMutedCallAction) {
        Task { @MainActor in
            self.muted = action.isMuted
            action.fulfill()
        }
    }

    nonisolated func provider(_ provider: CXProvider, didActivate audioSession: AVAudioSession) {
        let s = RTCAudioSession.sharedInstance()
        s.audioSessionDidActivate(audioSession)
        s.isAudioEnabled = true
        Task { @MainActor in self.applySpeaker() }
    }

    nonisolated func provider(_ provider: CXProvider, didDeactivate audioSession: AVAudioSession) {
        let s = RTCAudioSession.sharedInstance()
        s.audioSessionDidDeactivate(audioSession)
        s.isAudioEnabled = false
    }
}

// MARK: - PushKit (VoIP-пуши: звонок приходит, даже когда OXION закрыт)

extension CallManager: PKPushRegistryDelegate {
    nonisolated func pushRegistry(_ registry: PKPushRegistry, didUpdate pushCredentials: PKPushCredentials, for type: PKPushType) {
        let token = pushCredentials.token.map { String(format: "%02x", $0) }.joined()
        Task { @MainActor in
            CallManager.voipToken = token
            await CallManager.uploadVoip()
        }
    }

    static func uploadVoip() async {
        guard let t = voipToken, API.token != nil else { return }
        #if DEBUG
        let sandbox = true
        #else
        let sandbox = false
        #endif
        let _: OK? = try? await API.call("/push/voip", method: "POST", body: ["token": t, "sandbox": sandbox])
    }

    nonisolated func pushRegistry(_ registry: PKPushRegistry, didReceiveIncomingPushWith payload: PKPushPayload,
                                  for type: PKPushType, completion: @escaping () -> Void) {
        let d = payload.dictionaryPayload
        let id = d["call_id"] as? String ?? UUID().uuidString
        let chat = d["chat_id"] as? Int
        let video = d["video"] as? Bool ?? false
        let from = d["from"] as? [String: Any]
        let peer = Peer(id: from?["id"] as? Int, name: from?["name"] as? String ?? "OXION", photo: from?["photo"] as? String)
        MainActor.assumeIsolated {
            CallManager.shared.incoming(id: id, chatId: chat, video: video, peer: peer, fromPush: true, completion: completion)
        }
    }
}

// MARK: - WebRTC-соединение

final class CallRTC: NSObject, RTCPeerConnectionDelegate {
    private static let factory: RTCPeerConnectionFactory = {
        RTCPeerConnectionFactory(encoderFactory: RTCDefaultVideoEncoderFactory(), decoderFactory: RTCDefaultVideoDecoderFactory())
    }()

    private var pc: RTCPeerConnection?
    private var audioTrack: RTCAudioTrack?
    private(set) var localVideoTrack: RTCVideoTrack?
    private var capturer: RTCCameraVideoCapturer?
    private let video: Bool
    private(set) var isCaller = false
    var onState: ((RTCIceConnectionState) -> Void)?
    var onRemoteVideo: ((RTCVideoTrack) -> Void)?

    init(ice: [RTCIceServer], video: Bool) {
        self.video = video
        super.init()
        let cfg = RTCConfiguration()
        cfg.iceServers = ice
        cfg.sdpSemantics = .unifiedPlan
        cfg.continualGatheringPolicy = .gatherOnce
        cfg.bundlePolicy = .maxBundle
        let cons = RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: ["DtlsSrtpKeyAgreement": kRTCMediaConstraintsValueTrue])
        pc = Self.factory.peerConnection(with: cfg, constraints: cons, delegate: self)

        let aSrc = Self.factory.audioSource(with: RTCMediaConstraints(mandatoryConstraints: nil, optionalConstraints: nil))
        let a = Self.factory.audioTrack(with: aSrc, trackId: "a0")
        pc?.add(a, streamIds: ["s0"])
        audioTrack = a

        if video {
            let vSrc = Self.factory.videoSource()
            capturer = RTCCameraVideoCapturer(delegate: vSrc)
            let v = Self.factory.videoTrack(with: vSrc, trackId: "v0")
            pc?.add(v, streamIds: ["s0"])
            localVideoTrack = v
            startCapture(front: true)
        } else {
            // чтобы собеседник мог включить камеру — принимаем видео
            let ti = RTCRtpTransceiverInit()
            ti.direction = .recvOnly
            pc?.addTransceiver(of: .video, init: ti)
        }
    }

    private func startCapture(front: Bool) {
        guard let capturer else { return }
        let pos: AVCaptureDevice.Position = front ? .front : .back
        guard let dev = RTCCameraVideoCapturer.captureDevices().first(where: { $0.position == pos }) ?? RTCCameraVideoCapturer.captureDevices().first else { return }
        let formats = RTCCameraVideoCapturer.supportedFormats(for: dev)
        let fmt = formats.min { a, b in
            let da = CMVideoFormatDescriptionGetDimensions(a.formatDescription), db = CMVideoFormatDescriptionGetDimensions(b.formatDescription)
            return abs(Int(da.width) - 1280) < abs(Int(db.width) - 1280)
        } ?? formats.last
        guard let fmt else { return }
        let fps = Int(fmt.videoSupportedFrameRateRanges.map(\.maxFrameRate).max() ?? 30)
        capturer.startCapture(with: dev, format: fmt, fps: min(30, fps))
    }

    func switchCamera(front: Bool) {
        capturer?.stopCapture { [weak self] in self?.startCapture(front: front) }
    }

    func setMuted(_ m: Bool) { audioTrack?.isEnabled = !m }
    func setCamera(_ on: Bool) { localVideoTrack?.isEnabled = on }

    private var media: RTCMediaConstraints {
        RTCMediaConstraints(mandatoryConstraints: ["OfferToReceiveAudio": "true", "OfferToReceiveVideo": "true"], optionalConstraints: nil)
    }

    func makeOffer() async throws -> String {
        isCaller = true
        guard let pc else { throw CallError.noPC }
        let sdp: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
            pc.offer(for: media) { s, e in if let s { c.resume(returning: s) } else { c.resume(throwing: e ?? CallError.sdp) } }
        }
        try await setLocal(sdp)
        return try await gathered()
    }

    func accept(offer: String) async throws -> String {
        guard let pc else { throw CallError.noPC }
        try await setRemote(RTCSessionDescription(type: .offer, sdp: offer))
        let sdp: RTCSessionDescription = try await withCheckedThrowingContinuation { c in
            pc.answer(for: media) { s, e in if let s { c.resume(returning: s) } else { c.resume(throwing: e ?? CallError.sdp) } }
        }
        try await setLocal(sdp)
        findRemoteVideo()
        return try await gathered()
    }

    func setAnswer(_ sdp: String) async throws {
        try await setRemote(RTCSessionDescription(type: .answer, sdp: sdp))
        findRemoteVideo()
    }

    private func setLocal(_ d: RTCSessionDescription) async throws {
        guard let pc else { throw CallError.noPC }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setLocalDescription(d) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
        }
    }

    private func setRemote(_ d: RTCSessionDescription) async throws {
        guard let pc else { throw CallError.noPC }
        try await withCheckedThrowingContinuation { (c: CheckedContinuation<Void, Error>) in
            pc.setRemoteDescription(d) { e in if let e { c.resume(throwing: e) } else { c.resume() } }
        }
    }

    /// сервер передаёт SDP целиком (без отдельных кандидатов) — ждём, пока соберутся адреса
    private func gathered() async throws -> String {
        for _ in 0..<40 {
            if pc?.iceGatheringState == .complete { break }
            try? await Task.sleep(for: .milliseconds(100))
        }
        guard let s = pc?.localDescription?.sdp else { throw CallError.sdp }
        return s
    }

    private func findRemoteVideo() {
        guard let pc else { return }
        for t in pc.transceivers where t.mediaType == .video {
            if let v = t.receiver.track as? RTCVideoTrack { onRemoteVideo?(v); return }
        }
    }

    func close() {
        capturer?.stopCapture()
        pc?.close()
        pc = nil
    }

    enum CallError: LocalizedError {
        case noPC, sdp
        var errorDescription: String? { self == .noPC ? "Не удалось начать звонок" : "Ошибка соединения" }
    }

    // делегат
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange stateChanged: RTCSignalingState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didAdd stream: RTCMediaStream) {
        if let v = stream.videoTracks.first { onRemoteVideo?(v) }
    }
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove stream: RTCMediaStream) {}
    func peerConnectionShouldNegotiate(_ peerConnection: RTCPeerConnection) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceConnectionState) { onState?(newState) }
    func peerConnection(_ peerConnection: RTCPeerConnection, didChange newState: RTCIceGatheringState) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didGenerate candidate: RTCIceCandidate) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didRemove candidates: [RTCIceCandidate]) {}
    func peerConnection(_ peerConnection: RTCPeerConnection, didOpen dataChannel: RTCDataChannel) {}
}

// MARK: - Окно звонка: поверх всего приложения, можно свернуть в плашку

@MainActor
enum CallWindow {
    private static var window: PassWindow?

    final class PassWindow: UIWindow {
        override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
            let v = super.hitTest(point, with: event)
            return v === rootViewController?.view ? nil : v
        }
    }

    static func refresh() {
        let m = CallManager.shared
        let show = m.phase != .idle
        if show && window == nil {
            guard let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
            let w = PassWindow(windowScene: scene)
            w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 5)
            let host = UIHostingController(rootView: CallOverlay())
            host.view.backgroundColor = .clear
            w.rootViewController = host
            w.backgroundColor = .clear
            window = w
        }
        window?.isHidden = !show
    }
}

struct CallOverlay: View {
    @State private var m = CallManager.shared
    var body: some View {
        ZStack(alignment: .top) {
            Color.clear
            if m.expanded {
                CallScreen().transition(.move(edge: .bottom))
            } else if m.phase != .idle {
                Button { withAnimation(.spring(duration: 0.4)) { m.expanded = true } } label: {
                    HStack(spacing: 8) {
                        Image(systemName: m.video ? "video.fill" : "phone.fill")
                        Text(m.peer.name).lineLimit(1)
                        CallTimerText(onAt: m.onAt, fallback: "вызов…")
                    }
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16).padding(.vertical, 9)
                    .background(Color(hex: 0x34C759), in: Capsule())
                    .shadow(color: .black.opacity(0.25), radius: 8, y: 3)
                }
                .padding(.top, 56)
                .transition(.move(edge: .top).combined(with: .opacity))
            }
        }
        .animation(.spring(duration: 0.4), value: m.expanded)
    }
}

struct CallTimerText: View {
    let onAt: Date?
    let fallback: String
    var body: some View {
        if let onAt {
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                let s = max(0, Int(ctx.date.timeIntervalSince(onAt)))
                Text(String(format: "%d:%02d", s / 60, s % 60)).monospacedDigit()
            }
        } else {
            Text(fallback)
        }
    }
}

/// Видео из WebRTC в SwiftUI
struct RTCVideoView: UIViewRepresentable {
    let track: RTCVideoTrack?
    var fill = true
    var mirror = false

    final class Coord { var track: RTCVideoTrack? }
    func makeCoordinator() -> Coord { Coord() }

    func makeUIView(context: Context) -> RTCMTLVideoView {
        let v = RTCMTLVideoView()
        v.videoContentMode = fill ? .scaleAspectFill : .scaleAspectFit
        v.clipsToBounds = true
        return v
    }

    func updateUIView(_ v: RTCMTLVideoView, context: Context) {
        v.transform = mirror ? CGAffineTransform(scaleX: -1, y: 1) : .identity
        if context.coordinator.track !== track {
            context.coordinator.track?.remove(v)
            track?.add(v)
            context.coordinator.track = track
        }
    }

    static func dismantleUIView(_ v: RTCMTLVideoView, coordinator: Coord) {
        coordinator.track?.remove(v)
    }
}

// MARK: - Настройки звонков

struct CallSettingsView: View {
    @State private var m = CallManager.shared
    var body: some View {
        List {
            Section {
                Toggle("Интеграция со звонками iOS", isOn: $m.integration).tint(Color(hex: 0x34C759))
            } footer: {
                Text("Интеграция со звонками iOS позволит показывать звонки OXION на экране блокировки и в общей истории вызовов «Телефона». Если включена синхронизация с iCloud, ваша история вызовов будет синхронизироваться с Apple.")
            }
        }
        .navigationTitle("Звонки")
        .navigationBarTitleDisplayMode(.inline)
    }
}
