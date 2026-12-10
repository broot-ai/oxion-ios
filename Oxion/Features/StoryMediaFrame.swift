import SwiftUI
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Положение фото/видео в истории (как в Telegram)
// Двумя пальцами: двигать, увеличивать/уменьшать, поворачивать. Одним пальцем вверх-вниз — двигать,
// одним пальцем влево-вправо — «Улучшение». Двойное касание — вернуть как было.
// Если картинка меньше экрана — под ней размытая копия, как в Telegram.

struct StoryMediaTransform: Equatable {
    /// сдвиг центра в долях холста
    var offset: CGSize = .zero
    /// 1 = заполнить экран
    var scale: CGFloat = 1
    /// градусы, по часовой стрелке
    var angle: Double = 0
    var isIdentity: Bool { self == StoryMediaTransform() }

    /// размер «заполнения» холста картинкой с такими пропорциями
    static func fill(_ media: CGSize, in canvas: CGSize) -> CGSize {
        guard media.width > 0, media.height > 0 else { return canvas }
        let k = max(canvas.width / media.width, canvas.height / media.height)
        return CGSize(width: media.width * k, height: media.height * k)
    }
}

extension View {
    /// применить положение пользователя (порядок как в экспорте видео)
    func storyPlaced(_ m: StoryMediaTransform, canvas: CGSize) -> some View {
        self.scaleEffect(m.scale)
            .rotationEffect(.degrees(m.angle))
            .offset(x: m.offset.width * canvas.width, y: m.offset.height * canvas.height)
    }
}

/// Фото на холсте: размытый фон + само фото в нужном месте
struct StoryPlacedPhoto: View {
    let image: UIImage
    let transform: StoryMediaTransform
    let size: CGSize

    var body: some View {
        let f = StoryMediaTransform.fill(image.size, in: size)
        ZStack {
            Image(uiImage: image).resizable().scaledToFill()
                .frame(width: size.width, height: size.height)
                .blur(radius: 34, opaque: true)
                .overlay(Color.black.opacity(0.22))
                .clipped()
            Image(uiImage: image).resizable()
                .frame(width: f.width, height: f.height)
                .storyPlaced(transform, canvas: size)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Видео на холсте: тот же плеер дважды — размытый фон и само видео
struct StoryPlacedVideo: View {
    let player: AVPlayer
    let videoSize: CGSize
    let transform: StoryMediaTransform
    let size: CGSize

    var body: some View {
        let f = StoryMediaTransform.fill(videoSize, in: size)
        ZStack {
            if !transform.isIdentity {
                StoryVideoLayer(player: player)
                    .frame(width: size.width, height: size.height)
                    .blur(radius: 34, opaque: true)
                    .overlay(Color.black.opacity(0.22))
            }
            StoryVideoLayer(player: player)
                .frame(width: f.width, height: f.height)
                .storyPlaced(transform, canvas: size)
        }
        .frame(width: size.width, height: size.height)
        .clipped()
    }
}

/// Жесты по самой картинке. Лежит под наклейками и текстом — они ловят касания первыми.
struct StoryMediaGestures: UIViewRepresentable {
    let state: StoryEditState

    func makeCoordinator() -> C { C(state) }

    func makeUIView(context: Context) -> UIView {
        let v = UIView()
        v.backgroundColor = .clear
        let c = context.coordinator
        let pinch = UIPinchGestureRecognizer(target: c, action: #selector(C.pinch(_:)))
        let rot = UIRotationGestureRecognizer(target: c, action: #selector(C.rotate(_:)))
        let pan = UIPanGestureRecognizer(target: c, action: #selector(C.pan(_:)))
        pan.maximumNumberOfTouches = 2
        let dbl = UITapGestureRecognizer(target: c, action: #selector(C.reset(_:)))
        dbl.numberOfTapsRequired = 2
        for g in [pinch, rot, pan, dbl] as [UIGestureRecognizer] { g.delegate = c; v.addGestureRecognizer(g) }
        return v
    }

    func updateUIView(_ v: UIView, context: Context) { context.coordinator.state = state }

    @MainActor final class C: NSObject, UIGestureRecognizerDelegate {
        var state: StoryEditState
        init(_ s: StoryEditState) { state = s }

        private var startScale: CGFloat = 1
        private var startAngle: Double = 0
        private var startOffset: CGSize = .zero
        private var startEnhance: Double = 0
        private var enhancing = false
        private var snappedAngle = false
        private var snappedCenter = false

        nonisolated func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith o: UIGestureRecognizer) -> Bool { true }

        @objc func pinch(_ g: UIPinchGestureRecognizer) {
            switch g.state {
            case .began: startScale = state.media.scale
            case .changed: state.media.scale = min(8, max(0.2, startScale * g.scale))
            default: break
            }
        }

        @objc func rotate(_ g: UIRotationGestureRecognizer) {
            switch g.state {
            case .began: startAngle = state.media.angle; snappedAngle = false
            case .changed:
                let a = startAngle + Double(g.rotation) * 180 / .pi
                let n = (a / 90).rounded() * 90
                if abs(a - n) < 4 {
                    if !snappedAngle { snappedAngle = true; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    state.media.angle = n
                } else {
                    snappedAngle = false
                    state.media.angle = a
                }
            default: break
            }
        }

        @objc func pan(_ g: UIPanGestureRecognizer) {
            guard let v = g.view, v.bounds.width > 0 else { return }
            let t = g.translation(in: v)
            switch g.state {
            case .began:
                startOffset = state.media.offset
                startEnhance = state.adjust.enhance
                let vel = g.velocity(in: v)
                // один палец и движение вбок — «Улучшение», как в Telegram
                enhancing = g.numberOfTouches == 1 && abs(vel.x) > abs(vel.y) * 1.3
                if enhancing { state.enhanceHUD = true }
            case .changed:
                if enhancing && g.numberOfTouches > 1 {
                    // поставили второй палец — значит, хотят двигать: отменяем улучшение
                    enhancing = false
                    state.adjust.enhance = startEnhance
                    state.enhanceHUD = false
                    g.setTranslation(.zero, in: v)
                    startOffset = state.media.offset
                    return
                }
                if enhancing {
                    state.adjust.enhance = min(1, max(0, startEnhance + Double(t.x / (v.bounds.width * 0.9))))
                } else {
                    var o = CGSize(width: startOffset.width + t.x / v.bounds.width,
                                   height: startOffset.height + t.y / v.bounds.height)
                    // «магнит» к центру
                    let near = abs(o.width) < 0.015 && abs(o.height) < 0.015
                    if near { o = .zero }
                    if near != snappedCenter {
                        snappedCenter = near
                        if near { UIImpactFeedbackGenerator(style: .light).impactOccurred() }
                    }
                    state.media.offset = o
                }
            default:
                if enhancing {
                    Task { @MainActor in
                        try? await Task.sleep(for: .seconds(0.7))
                        withAnimation(.easeOut(duration: 0.3)) { self.state.enhanceHUD = false }
                    }
                }
                enhancing = false
            }
        }

        @objc func reset(_ g: UITapGestureRecognizer) {
            guard !state.media.isIdentity else { return }
            withAnimation(.spring(duration: 0.4, bounce: 0.2)) { state.media = StoryMediaTransform() }
            Haptic.tap(.light)
        }
    }
}

/// Большая надпись «Улучшение 35» слева сверху, пока ведёте пальцем
struct StoryEnhanceHUD: View {
    let value: Double
    var body: some View {
        VStack(alignment: .leading, spacing: -4) {
            Text("Улучшение").font(.system(size: 26, weight: .medium))
            Text("\(Int((value * 100).rounded()))").font(.system(size: 56, weight: .regular).monospacedDigit())
                .contentTransition(.numericText())
        }
        .foregroundStyle(.white.opacity(0.92))
        .shadow(color: .black.opacity(0.4), radius: 6)
        .padding(.leading, 18).padding(.top, 70)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .allowsHitTesting(false)
    }
}

// MARK: - Видео: кадр холста с положением пользователя (для экспорта)

enum StoryVideoPlace {
    /// размер кадра на выходе: ширина 1080, высота по пропорциям холста (чётная)
    static func render(_ canvas: CGSize) -> CGSize {
        let w: CGFloat = 1080
        var h = (w * canvas.height / max(1, canvas.width)).rounded()
        if Int(h) % 2 == 1 { h += 1 }
        return CGSize(width: w, height: h)
    }

    /// src — кадр видео (уже повёрнутый), out — размер выхода. Возвращает фон + видео в нужном месте.
    static func frame(_ src: CIImage, m: StoryMediaTransform, out: CGSize) -> CIImage {
        let e = src.extent
        let rect = CGRect(origin: .zero, size: out)
        let fill = max(out.width / e.width, out.height / e.height)
        let bgT = CGAffineTransform(translationX: -e.midX, y: -e.midY)
            .concatenating(CGAffineTransform(scaleX: fill, y: fill))
            .concatenating(CGAffineTransform(translationX: out.width / 2, y: out.height / 2))
        let blur = CIFilter.gaussianBlur()
        blur.inputImage = src.transformed(by: bgT).clampedToExtent()
        blur.radius = 40
        let dim = CIFilter.colorControls()
        dim.inputImage = blur.outputImage
        dim.brightness = -0.1
        let bg = (dim.outputImage ?? src).cropped(to: rect)
        // в Core Image ось Y вверх: поворот и сдвиг по Y — с обратным знаком
        let t = CGAffineTransform(translationX: -e.midX, y: -e.midY)
            .concatenating(CGAffineTransform(scaleX: fill * m.scale, y: fill * m.scale))
            .concatenating(CGAffineTransform(rotationAngle: -m.angle * .pi / 180))
            .concatenating(CGAffineTransform(translationX: out.width / 2 + m.offset.width * out.width,
                                             y: out.height / 2 - m.offset.height * out.height))
        return src.transformed(by: t).composited(over: bg).cropped(to: rect)
    }
}
