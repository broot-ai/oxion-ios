import SwiftUI
import AVFoundation
import VisionKit

// MARK: - Камера прямо в чате (как в ChatGPT)
// Карточка поднимается снизу поверх чата. Снизу: «назад», белый спуск, справа «…».
// «…» раскрывается столбиком: Сканировать (документ), вспышка, смена камеры; сама кнопка становится крестиком.

@MainActor @Observable
final class ChatCameraModel: NSObject, AVCapturePhotoCaptureDelegate {
    enum Flash: Int, CaseIterable { case off, auto, on
        var icon: String { switch self { case .off: "bolt.slash.fill"; case .auto: "bolt.badge.automatic.fill"; case .on: "bolt.fill" } }
        var title: String { switch self { case .off: "Вспышка выкл."; case .auto: "Авто"; case .on: "Вспышка вкл." } }
        var mode: AVCaptureDevice.FlashMode { switch self { case .off: .off; case .auto: .auto; case .on: .on } }
    }

    let session = AVCaptureSession()
    var ready = false
    var denied = false
    var front = false
    var flash: Flash = .off
    private let photo = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var onPhoto: ((UIImage?) -> Void)?
    var zoomFactor: CGFloat { input?.device.videoZoomFactor ?? 1 }

    func prepare() async {
        guard await AVCaptureDevice.requestAccess(for: .video) else { denied = true; return }
        if !ready {
            session.beginConfiguration()
            session.sessionPreset = .photo
            setCamera(front: false)
            if session.canAddOutput(photo) { session.addOutput(photo) }
            session.commitConfiguration()
            orient()
            ready = true
        }
        let s = session
        await Task.detached { if !s.isRunning { s.startRunning() } }.value
    }

    private func setCamera(front f: Bool) {
        if let v = input { session.removeInput(v) }
        let types: [AVCaptureDevice.DeviceType] = f ? [.builtInTrueDepthCamera, .builtInWideAngleCamera]
                                                    : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
        let dev = AVCaptureDevice.DiscoverySession(deviceTypes: types, mediaType: .video, position: f ? .front : .back).devices.first
        if let dev, let i = try? AVCaptureDeviceInput(device: dev), session.canAddInput(i) {
            session.addInput(i)
            input = i
            // на мульти-камерах начинаем с обычного 1×
            if !f, let sw = dev.virtualDeviceSwitchOverVideoZoomFactors.first, (try? dev.lockForConfiguration()) != nil {
                dev.videoZoomFactor = CGFloat(truncating: sw)
                dev.unlockForConfiguration()
            }
        }
        front = f
    }

    private func orient() {
        if let c = photo.connection(with: .video) {
            if c.isVideoRotationAngleSupported(90) { c.videoRotationAngle = 90 }
            if c.isVideoMirroringSupported { c.automaticallyAdjustsVideoMirroring = false; c.isVideoMirrored = front }
        }
    }

    func flip() {
        guard ready else { return }
        session.beginConfiguration()
        setCamera(front: !front)
        session.commitConfiguration()
        orient()
        Haptic.tap(.light)
    }

    func nextFlash() {
        let all = Flash.allCases
        flash = all[(flash.rawValue + 1) % all.count]
        Haptic.tap(.light)
    }

    func zoom(_ factor: CGFloat) {
        guard let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
        d.videoZoomFactor = max(d.minAvailableVideoZoomFactor, min(min(d.maxAvailableVideoZoomFactor, 10), factor))
        d.unlockForConfiguration()
    }

    /// фокус и экспозиция в точку касания (0…1 в координатах превью)
    func focus(_ p: CGPoint) {
        guard let d = input?.device, (try? d.lockForConfiguration()) != nil else { return }
        // превью повёрнуто: x камеры = y экрана
        let cp = CGPoint(x: p.y, y: front ? p.x : 1 - p.x)
        if d.isFocusPointOfInterestSupported { d.focusPointOfInterest = cp; d.focusMode = .autoFocus }
        if d.isExposurePointOfInterestSupported { d.exposurePointOfInterest = cp; d.exposureMode = .autoExpose }
        d.unlockForConfiguration()
    }

    func shoot(_ done: @escaping (UIImage?) -> Void) {
        guard ready else { return }
        onPhoto = done
        let st = AVCapturePhotoSettings()
        if photo.supportedFlashModes.contains(flash.mode) { st.flashMode = flash.mode }
        photo.capturePhoto(with: st, delegate: self)
        Haptic.tap(.medium)
    }

    func shutdown() {
        let s = session
        Task.detached { if s.isRunning { s.stopRunning() } }
    }

    nonisolated func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto p: AVCapturePhoto, error: Error?) {
        let img = p.fileDataRepresentation().flatMap { UIImage(data: $0) }
        Task { @MainActor in onPhoto?(img); onPhoto = nil }
    }
}

/// Карточка камеры. onSend получает готовые снимки (фото или страницы скана).
struct ChatCameraCard: View {
    var onClose: () -> Void
    var onSend: ([UIImage]) -> Void
    /// для демо-скриншотов: сразу раскрытые доп. функции
    var startExpanded = false

    @State private var cam = ChatCameraModel()
    @State private var expanded = false
    @State private var showScanLabel = false
    @State private var shot: UIImage?
    @State private var scanning = false
    @State private var flashBlink = false
    @State private var focusAt: CGPoint?
    @State private var zoomStart: CGFloat?
    /// синяя точка на «…» — пока человек ни разу не открыл доп. функции
    @AppStorage("chatCam.seenMore") private var seenMore = false

    private let corner: CGFloat = 46

    var body: some View {
        GeometryReader { g in
            ZStack {
                Color.black
                if let shot {
                    Image(uiImage: shot).resizable().scaledToFill()
                        .frame(width: g.size.width, height: g.size.height).clipped()
                        .transition(.opacity)
                } else if cam.denied {
                    VStack(spacing: 10) {
                        Image(systemName: "camera.fill").font(.largeTitle).foregroundStyle(.white.opacity(0.6))
                        Text("Нет доступа к камере").font(.headline).foregroundStyle(.white)
                        Button("Открыть настройки") {
                            if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                        }
                        .buttonStyle(.glass)
                    }
                } else {
                    CameraPreviewLayer(session: cam.session)
                        .opacity(cam.ready ? 1 : 0)
                        .animation(.easeOut(duration: 0.35), value: cam.ready)
                        .gesture(SpatialTapGesture().onEnded { v in
                            focusAt = v.location
                            cam.focus(CGPoint(x: v.location.x / g.size.width, y: v.location.y / g.size.height))
                            Haptic.tap(.light)
                            Task { try? await Task.sleep(for: .seconds(0.9)); withAnimation { focusAt = nil } }
                        })
                        .simultaneousGesture(MagnifyGesture().onChanged { v in
                            if zoomStart == nil { zoomStart = cam.zoomFactor }
                            cam.zoom((zoomStart ?? 1) * v.magnification)
                        }.onEnded { _ in zoomStart = nil })
                    if let f = focusAt {
                        RoundedRectangle(cornerRadius: 10).stroke(.yellow, lineWidth: 1.5)
                            .frame(width: 70, height: 70).position(f)
                            .transition(.scale(scale: 1.4).combined(with: .opacity))
                    }
                }
                Color.white.opacity(flashBlink ? 0.85 : 0).allowsHitTesting(false)
            }
            .overlay(alignment: .bottom) { controls }
            .clipShape(.rect(cornerRadius: corner, style: .continuous))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        }
        .task {
            if startExpanded { expanded = true; showScanLabel = true }
            await cam.prepare()
        }
        .onDisappear { cam.shutdown() }
        .sheet(isPresented: $scanning) {
            DocScanSheet { pages in
                scanning = false
                if !pages.isEmpty { onSend(pages) } else { Task { await cam.prepare() } }
            }
            .ignoresSafeArea()
        }
    }

    // MARK: кнопки

    @ViewBuilder private var controls: some View {
        GlassEffectContainer(spacing: 14) {
            HStack(alignment: .bottom) {
                if shot == nil {
                    circle("chevron.left") { close() }
                } else {
                    circle("arrow.uturn.backward") { withAnimation(.snappy) { shot = nil } }
                }
                Spacer()
                shutter
                Spacer()
                if shot == nil { moreColumn } else {
                    Button {
                        if let s = shot { Haptic.success(); onSend([s]) }
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 18, weight: .bold))
                            .foregroundStyle(Color.onLime)
                            .frame(width: 46, height: 46)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.tint(.lime).interactive(), in: .circle)
                    .transition(.scale.combined(with: .opacity))
                }
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 14)
        }
    }

    private var shutter: some View {
        Button {
            guard shot == nil else { return }
            withAnimation(.linear(duration: 0.06)) { flashBlink = true }
            withAnimation(.easeOut(duration: 0.3).delay(0.06)) { flashBlink = false }
            cam.shoot { img in
                guard let img else { return }
                withAnimation(.smooth(duration: 0.3)) { shot = img; expanded = false }
            }
        } label: {
            Circle().fill(.white)
                .frame(width: 58, height: 58)
                .padding(5)
                .glassEffect(.regular.interactive(), in: .circle)
        }
        .buttonStyle(ShutterPress())
        .opacity(shot == nil ? 1 : 0.35)
        .disabled(shot != nil || !cam.ready)
    }

    /// «…» → столбик доп. функций, сама кнопка превращается в крестик
    private var moreColumn: some View {
        VStack(alignment: .trailing, spacing: 12) {
            if expanded {
                Button { openScan() } label: {
                    HStack(spacing: 8) {
                        if showScanLabel {
                            Text("Сканировать").font(.subheadline.weight(.semibold))
                                .fixedSize()
                                .transition(.move(edge: .trailing).combined(with: .opacity))
                        }
                        Image(systemName: "doc.viewfinder").font(.system(size: 17, weight: .semibold))
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, showScanLabel ? 14 : 0)
                    .frame(minWidth: 46, minHeight: 46)
                    .contentShape(.capsule)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.tint(.black.opacity(0.25)).interactive(), in: .capsule)
                .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.6, anchor: .bottom)))

                circle(cam.flash.icon) { cam.nextFlash() }
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityLabel(cam.flash.title)
                    .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.6, anchor: .bottom)))
                circle("arrow.triangle.2.circlepath") { cam.flip() }
                    .accessibilityLabel("Сменить камеру")
                    .transition(.move(edge: .bottom).combined(with: .opacity).combined(with: .scale(scale: 0.6, anchor: .bottom)))
            }
            circle(expanded ? "xmark" : "ellipsis") {
                seenMore = true
                withAnimation(.spring(duration: 0.38, bounce: 0.25)) { expanded.toggle() }
                if expanded {
                    showScanLabel = false
                    // подпись «Сканировать» выезжает чуть позже, как в оригинале
                    Task {
                        try? await Task.sleep(for: .seconds(0.45))
                        if expanded { withAnimation(.spring(duration: 0.35, bounce: 0.2)) { showScanLabel = true } }
                    }
                } else { showScanLabel = false }
            }
            .contentTransition(.symbolEffect(.replace))
            .overlay(alignment: .topTrailing) {
                if !seenMore && !expanded {
                    Circle().fill(Color(hex: 0x2F7BF6)).frame(width: 9, height: 9).offset(x: -2, y: 1)
                }
            }
        }
    }

    private func circle(_ icon: String, action: @escaping () -> Void) -> some View {
        Button(action: { Haptic.tap(.light); action() }) {
            Image(systemName: icon).font(.system(size: 17, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 46, height: 46)
                .contentShape(.circle)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(.black.opacity(0.25)).interactive(), in: .circle)
    }

    private func openScan() {
        guard VNDocumentCameraViewController.isSupported else {
            OxAlert.show(icon: "doc.viewfinder", tint: .orange, title: "Сканер недоступен", message: "На этом устройстве нельзя сканировать документы")
            return
        }
        cam.shutdown()
        scanning = true
    }

    private func close() {
        cam.shutdown()
        onClose()
    }
}

private struct ShutterPress: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.88 : 1)
            .animation(.spring(duration: 0.25, bounce: 0.4), value: configuration.isPressed)
    }
}

/// Системный сканер документов: выравнивает лист, убирает перспективу
struct DocScanSheet: UIViewControllerRepresentable {
    var done: ([UIImage]) -> Void
    func makeCoordinator() -> C { C(done: done) }
    func makeUIViewController(context: Context) -> VNDocumentCameraViewController {
        let v = VNDocumentCameraViewController()
        v.delegate = context.coordinator
        return v
    }
    func updateUIViewController(_ v: VNDocumentCameraViewController, context: Context) {}

    final class C: NSObject, VNDocumentCameraViewControllerDelegate {
        let done: ([UIImage]) -> Void
        init(done: @escaping ([UIImage]) -> Void) { self.done = done }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFinishWith scan: VNDocumentCameraScan) {
            done((0..<scan.pageCount).map { scan.imageOfPage(at: $0) })
        }
        func documentCameraViewControllerDidCancel(_ c: VNDocumentCameraViewController) { done([]) }
        func documentCameraViewController(_ c: VNDocumentCameraViewController, didFailWithError error: Error) { done([]) }
    }
}
