import SwiftUI
import UIKit
import PencilKit
import PhotosUI
import AVFoundation
import CoreImage
import CoreImage.CIFilterBuiltins

// MARK: - Редактор истории (как в Telegram): рисунок разными маркерами, текст со шрифтами,
// стикеры (эмодзи, фото, фигуры), настройки изображения. Плюс «поделиться веткой в истории».

// MARK: модель

enum StoryFont: String, CaseIterable, Identifiable {
    case system, typewriter, avenir, courier, noteworthy, georgia, papyrus, snell
    var id: String { rawValue }
    var title: String {
        switch self {
        case .system: "San Francisco"
        case .typewriter: "Typewriter"
        case .avenir: "Avenir Next"
        case .courier: "Courier New"
        case .noteworthy: "Noteworthy"
        case .georgia: "Georgia"
        case .papyrus: "Papyrus"
        case .snell: "Snell Roundhand"
        }
    }
    func font(_ size: CGFloat) -> Font {
        switch self {
        case .system: .system(size: size, weight: .bold)
        case .typewriter: .custom("AmericanTypewriter-Semibold", size: size)
        case .avenir: .custom("AvenirNext-DemiBoldItalic", size: size)
        case .courier: .custom("CourierNewPS-BoldMT", size: size)
        case .noteworthy: .custom("Noteworthy-Bold", size: size)
        case .georgia: .custom("Georgia-Bold", size: size)
        case .papyrus: .custom("Papyrus", size: size)
        case .snell: .custom("SnellRoundhand-Bold", size: size)
        }
    }
}

enum StoryTextStyle: Int, CaseIterable { case plain, filled, soft, outline }
enum StoryShapeKind: String, CaseIterable, Identifiable {
    case rect, ellipse, bubble, star, arrow
    var id: String { rawValue }
    var title: String {
        switch self {
        case .rect: "Прямоугольник"
        case .ellipse: "Эллипс"
        case .bubble: "Облако"
        case .star: "Звезда"
        case .arrow: "Стрелка"
        }
    }
    var icon: String {
        switch self {
        case .rect: "square"
        case .ellipse: "circle"
        case .bubble: "bubble.left"
        case .star: "star"
        case .arrow: "arrow.up.right"
        }
    }
}

struct StoryPostCardData: Equatable {
    let postId: Int
    let author: String
    let avatar: UIImage?
    let text: String
    let photo: UIImage?
    let seal: Bool
}

struct StoryOverlay: Identifiable, Equatable {
    enum Kind: Equatable { case text, emoji, image, shape, post, link, geo, weather, reaction, widget }
    let id = UUID()
    var kind: Kind
    var center = CGPoint(x: 0.5, y: 0.45)     // доли холста
    var scale: CGFloat = 1
    var angle: Double = 0                     // градусы
    var text = ""
    var color: Color = .white
    var style: StoryTextStyle = .plain
    var align: TextAlignment = .center
    var font: StoryFont = .system
    var emoji = ""
    var image: UIImage?
    var shape: StoryShapeKind = .rect
    var post: StoryPostCardData?
    // интерактивные наклейки
    var url = ""
    var lat: Double = 0
    var lon: Double = 0
    var temp = 0
    var wcode = 0
    var day = true
    var variant = 0            // стиль наклейки (по нажатию меняется)
    var widget: StoryWidgetKind = .weekRing
    var wdata: StoryWidgetData?

    static func == (a: StoryOverlay, b: StoryOverlay) -> Bool {
        a.id == b.id && a.center == b.center && a.scale == b.scale && a.angle == b.angle && a.text == b.text
            && a.color == b.color && a.style == b.style && a.font == b.font && a.emoji == b.emoji && a.shape == b.shape
            && a.variant == b.variant && a.url == b.url && a.widget == b.widget
    }

    /// интерактивная наклейка → «зона» для зрителя (ссылка, карта, реакция, ветка)
    func area(rect: CGRect) -> [String: Any]? {
        let r = [rect.minX, rect.minY, rect.width, rect.height]
        switch kind {
        case .link: return ["type": "url", "rect": r, "url": url, "title": text]
        case .geo: return ["type": "geo", "rect": r, "lat": lat, "lon": lon, "title": text]
        case .reaction: return ["type": "reaction", "rect": r, "emoji": emoji]
        case .post: return post.map { ["type": "post", "rect": r, "id": $0.postId] }
        case .widget:
            guard let d = wdata else { return nil }
            switch widget {
            case .lastWorkout: return d.last.map { ["type": "workout", "rect": r, "id": $0.id] }
            case .book, .trainerCard: return d.trainer.map { ["type": "trainer", "rect": r, "id": $0.id] }
            case .profile: return d.userId.map { ["type": "profile", "rect": r, "id": $0, "title": d.name ?? ""] }
            default: return nil
            }
        default: return nil
        }
    }
}

struct StoryAdjust: Equatable {
    var enhance: Double = 0
    var brightness: Double = 0
    var contrast: Double = 0
    var saturation: Double = 0
    var warmth: Double = 0
    var isIdentity: Bool { self == StoryAdjust() }

    private static let ctx = CIContext()

    func apply(_ input: CIImage) -> CIImage {
        guard !isIdentity else { return input }
        var o = input
        if enhance > 0 {
            let v = CIFilter.vibrance(); v.inputImage = o; v.amount = Float(enhance * 0.9)
            o = v.outputImage ?? o
        }
        let cc = CIFilter.colorControls()
        cc.inputImage = o
        cc.brightness = Float(brightness * 0.22)
        cc.contrast = Float(1 + contrast * 0.35 + enhance * 0.1)
        cc.saturation = Float(1 + saturation * 0.8 + enhance * 0.12)
        o = cc.outputImage ?? o
        if warmth != 0 {
            let t = CIFilter.temperatureAndTint()
            t.inputImage = o
            t.neutral = CIVector(x: 6500, y: 0)
            t.targetNeutral = CIVector(x: 6500 + warmth * 1800, y: 0)
            o = t.outputImage ?? o
        }
        return o.cropped(to: input.extent)
    }

    func apply(_ img: UIImage) -> UIImage {
        guard !isIdentity, let ci = CIImage(image: img) else { return img }
        let out = apply(ci)
        guard let cg = Self.ctx.createCGImage(out, from: out.extent) else { return img }
        return UIImage(cgImage: cg, scale: img.scale, orientation: img.imageOrientation)
    }
}

enum StoryTool: String, CaseIterable, Identifiable {
    case pen, arrow, marker, liner, pencil, crayon, eraser
    var id: String { rawValue }
    var title: String {
        switch self {
        case .pen: "Ручка"
        case .arrow: "Стрелка"
        case .marker: "Маркер"
        case .liner: "Неон"
        case .pencil: "Карандаш"
        case .crayon: "Мелок"
        case .eraser: "Ластик"
        }
    }
    var icon: String {
        switch self {
        case .pen: "pencil.tip"
        case .arrow: "arrow.up.right"
        case .marker: "highlighter"
        case .liner: "pencil.line"
        case .pencil: "pencil"
        case .crayon: "paintbrush.pointed.fill"
        case .eraser: "eraser.fill"
        }
    }
    var ink: PKInk.InkType {
        switch self {
        case .pen, .arrow: .pen
        case .marker: .marker
        case .liner: .monoline
        case .pencil: .pencil
        case .crayon: .crayon
        case .eraser: .pen
        }
    }
}

@MainActor @Observable
final class StoryEditState {
    enum Mode { case none, draw, text, adjust }
    var mode: Mode = .none
    var overlays: [StoryOverlay] = []
    var drawing = PKDrawing()
    var adjust = StoryAdjust()
    var tool: StoryTool = .pen
    var color: Color = Color(hex: 0xFF453A)
    var width: CGFloat = 8
    var editing: UUID?
    var dragging: UUID?
    var overTrash = false
    var canvas: CGSize = .zero
    var undo: [PKDrawing] = []
    /// размеры наклеек без масштаба (для зон нажатия у зрителя)
    var sizes: [UUID: CGSize] = [:]
    /// у какой реакции открыт выбор эмодзи
    var reactionPicker: UUID?
    /// направляющие «магнита» при перетаскивании
    var guides: Set<StoryGuide> = []
    var angleSnapped = false
    /// звук к истории
    var audio: StoryAudio?
    var muted = false
    var paused = false
    /// где и как лежит само фото/видео (пальцами)
    var media = StoryMediaTransform()
    /// показывать большую надпись «Улучшение»
    var enhanceHUD = false

    func add(_ o: StoryOverlay) {
        withAnimation(.spring(duration: 0.35, bounce: 0.3)) { overlays.append(o) }
        Haptic.tap(.soft)
    }
    func remove(_ id: UUID) {
        withAnimation(.smooth(duration: 0.2)) { overlays.removeAll { $0.id == id } }
    }
    func bringToFront(_ id: UUID) {
        guard let i = overlays.firstIndex(where: { $0.id == id }), i != overlays.count - 1 else { return }
        let o = overlays.remove(at: i)
        overlays.append(o)
    }
    var hasEdits: Bool { !overlays.isEmpty || !drawing.strokes.isEmpty || !adjust.isIdentity || !media.isIdentity }
}

/// Что дальше уходит в публикацию
struct StoryExport: Identifiable {
    let id = UUID()
    let media: StoryMedia
    let linkPost: Int?
    let linkRect: CGRect?        // доли холста
    var areas: [[String: Any]] = []
}

// MARK: - Экран редактора

struct StoryEditorView: View {
    let media: StoryMedia
    let player: AVPlayer?
    @Binding var caption: String
    var initialOverlays: [StoryOverlay] = []
    /// для демо-скриншотов: сразу подвинутое фото
    var initialMedia: StoryMediaTransform? = nil
    var onBack: () -> Void
    var onNext: (StoryExport) -> Void

    @State private var st = StoryEditState()
    @State private var preview: UIImage?
    @State private var stickers = false
    @State private var linkSheet = false
    @State private var geoSheet = false
    @State private var soundSheet = false
    @State private var widgetsSheet = false
    @State private var exporting = false
    @State private var drawBackup: PKDrawing?
    @State private var adjustBackup: StoryAdjust?
    @State private var audioPlayer: AVPlayer?
    @State private var savedToast = false
    @State private var videoSize: CGSize = CGSize(width: 1080, height: 1920)
    @State private var instaShare: ShareImage?
    @AppStorage("story.period") private var period = 24

    static let blue = Color(hex: 0x3478F6)

    var body: some View {
        VStack(spacing: 10) {
            GeometryReader { g in
                let size = fit(g.size)
                ZStack {
                    canvas(size)
                        .frame(width: size.width, height: size.height)
                        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    if st.mode == .draw { drawChrome(size) }
                    if st.mode == .adjust { adjustPanel.frame(maxHeight: .infinity, alignment: .bottom) }
                }
                .frame(width: g.size.width, height: g.size.height)
                .onAppear { st.canvas = size }
                .onChange(of: g.size) { st.canvas = fit(g.size) }
            }
            bottomBar
                .padding(.horizontal, 14)
                .padding(.bottom, 6)
        }
        .overlay { if st.editing != nil { StoryTextEditor(state: st) } }

        .sheet(isPresented: $stickers) {
            StoryStickerSheet(onPick: { o in st.add(o) },
                              onLink: { linkSheet = true },
                              onGeo: { geoSheet = true },
                              onSound: { soundSheet = true },
                              onResults: { widgetsSheet = true })
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
                .presentationBackground(.ultraThinMaterial)
        }
        .sheet(isPresented: $linkSheet) {
            StoryLinkSheet { url, title in
                var o = StoryOverlay(kind: .link); o.url = url; o.text = title
                st.add(o)
            }
        }
        .sheet(isPresented: $geoSheet) {
            StoryGeoSheet { title, lat, lon in
                var o = StoryOverlay(kind: .geo); o.text = title; o.lat = lat; o.lon = lon
                st.add(o)
            }
        }
        .sheet(item: $instaShare) { s in
            ActivitySheet(items: [s.image]).presentationDetents([.medium, .large])
        }
        .sheet(isPresented: $widgetsSheet) {
            StoryWidgetsSheet { o in st.add(o) }
        }
        .sheet(isPresented: $soundSheet) {
            StorySoundSheet { a in
                st.audio = a
                startAudio()
            }
        }
        .task(id: st.adjust) { await refreshPreview() }
        .onAppear {
            if st.overlays.isEmpty && !initialOverlays.isEmpty { st.overlays = initialOverlays }
            if let m = initialMedia, st.media.isIdentity { st.media = m }
        }
        .onDisappear { audioPlayer?.pause() }
        .preferredColorScheme(.dark)
    }

    private func fit(_ s: CGSize) -> CGSize {
        let w = min(s.width, s.height * 9 / 16)
        return CGSize(width: max(1, w), height: max(1, w * 16 / 9))
    }

    // MARK: холст
    @ViewBuilder private func canvas(_ size: CGSize) -> some View {
        ZStack {
            base(size)
            StoryMediaGestures(state: st)
                .allowsHitTesting(st.mode == .none && st.editing == nil)
            if st.enhanceHUD { StoryEnhanceHUD(value: st.adjust.enhance).transition(.opacity) }
            if st.reactionPicker != nil {
                // тап мимо выбора реакции — закрыть
                Color.clear.contentShape(Rectangle())
                    .onTapGesture { withAnimation { st.reactionPicker = nil } }
            }
            StoryCanvasView(state: st)
                .allowsHitTesting(st.mode == .draw)
            ForEach($st.overlays) { $o in
                StoryOverlayItem(o: $o, state: st, size: size)
                    .allowsHitTesting(st.mode == .none)
            }
            if st.dragging != nil { StoryGuidesView(guides: st.guides, size: size) }
            if st.dragging != nil {
                Image(systemName: "trash")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(.white)
                    .frame(width: 54, height: 54)
                    .background(st.overTrash ? Color.red : Color.black.opacity(0.35), in: Circle())
                    .overlay(Circle().stroke(.white, lineWidth: 2))
                    .scaleEffect(st.overTrash ? 1.2 : 1)
                    .animation(.spring(duration: 0.25), value: st.overTrash)
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .padding(.bottom, 24)
                    .allowsHitTesting(false)
            }
            if st.mode == .none && st.dragging == nil {
                topControls
                VStack(spacing: 8) {
                    if let a = st.audio {
                        StoryTrimBar(audio: a) { start in
                            st.audio?.start = start
                            restartAudio()
                        }
                        .padding(.horizontal, 10)
                    }
                    // подпись внизу холста
                    HStack(spacing: 8) {
                        TextField("", text: $caption, prompt: Text("Добавить подпись…").foregroundStyle(.white.opacity(0.45)), axis: .vertical)
                            .lineLimit(1...3)
                            .multilineTextAlignment(caption.isEmpty ? .center : .leading)
                            .font(.system(size: 18, weight: .medium))
                            .foregroundStyle(.white)
                            .tint(Self.blue)
                            .padding(.horizontal, 20).padding(.vertical, 13)
                            .background(Color(white: 0.15).opacity(0.94), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                            .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).stroke(.white.opacity(0.08), lineWidth: 1))
                            .overlay(alignment: .trailing) { periodMenu.padding(.trailing, 8) }
                        Button { Task { await shareInstagram() } } label: {
                            Image(systemName: "camera.circle")
                                .font(.system(size: 26, weight: .regular))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Поделиться в Instagram")
                    }
                    .padding(.horizontal, 10)
                }
                .padding(.bottom, 10)
                .frame(maxHeight: .infinity, alignment: .bottom)
            }
            if savedToast {
                Label("Сохранено в «Фото»", systemImage: "checkmark.circle.fill")
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                    .padding(.horizontal, 14).padding(.vertical, 10)
                    .background(.black.opacity(0.6), in: Capsule())
                    .transition(.opacity.combined(with: .scale))
            }
        }
    }

    /// сверху справа: пауза, звук, сохранить
    private var topControls: some View {
        HStack(spacing: 18) {
            if isVideo || st.audio != nil {
                Button {
                    st.paused.toggle()
                    if st.paused { player?.pause(); audioPlayer?.pause() } else { player?.play(); audioPlayer?.play() }
                } label: { Image(systemName: st.paused ? "play.circle" : "pause.circle") }
                Button {
                    st.muted.toggle()
                    player?.isMuted = st.muted
                    audioPlayer?.isMuted = st.muted
                } label: { Image(systemName: st.muted ? "speaker.slash" : "speaker.wave.2") }
            }
            Button { Task { await saveToPhotos() } } label: { Image(systemName: "arrow.down.to.line").accessibilityLabel("Скачать") }
        }
        .font(.system(size: 20, weight: .medium))
        .foregroundStyle(.white)
        .shadow(color: .black.opacity(0.35), radius: 4)
        .buttonStyle(.plain)
        .padding(.top, 14).padding(.trailing, 16)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
    }

    private var isVideo: Bool { if case .video = media { return true } else { return false } }

    /// «24» в поле подписи: сколько часов история будет видна (как в Telegram)
    private var periodMenu: some View {
        Menu {
            Section("Выберите, как долго история будет видна.") {
                ForEach([6, 12, 24, 48], id: \.self) { h in
                    Button {
                        period = h
                        Haptic.tap(.light)
                    } label: {
                        if period == h { Label("\(h) " + RU.plural(h, "час", "часа", "часов"), systemImage: "checkmark") } else { Text("\(h) " + RU.plural(h, "час", "часа", "часов")) }
                    }
                }
            }
        } label: {
            ZStack {
                Circle().stroke(.white.opacity(0.85), style: StrokeStyle(lineWidth: 1.6, dash: [2.6, 2]))
                Text("\(period)").font(.system(size: 10.5, weight: .bold, design: .rounded)).foregroundStyle(.white)
            }
            .frame(width: 24, height: 24)
            .frame(width: 40, height: 40)
            .contentShape(Rectangle())
        }
        .accessibilityLabel("Сколько часов видна история: \(period)")
    }

    /// Instagram Stories: картинка уходит фоном в Instagram; если Instagram нет — обычное «Поделиться»
    private func shareInstagram() async {
        st.editing = nil
        guard case .photo(let i) = media else {
            OxAlert.show(icon: "info.circle", title: "Видео можно отправить после публикации", message: "Сохраните историю и выложите её в Instagram из «Фото»")
            return
        }
        let size = st.canvas
        guard size.width > 1 else { return }
        let r = ImageRenderer(content: StoryRenderLayer(state: st, base: st.adjust.apply(i.oxResized(maxSide: 2200)), size: size))
        r.scale = 1080 / size.width
        r.isOpaque = true
        guard let img = r.uiImage else { return }
        let bundle = Bundle.main.bundleIdentifier ?? "ru.oxion.app"
        if let u = URL(string: "instagram-stories://share?source_application=\(bundle)"),
           UIApplication.shared.canOpenURL(u), let png = img.pngData() {
            UIPasteboard.general.setItems([["com.instagram.sharedSticker.backgroundImage": png]],
                                          options: [.expirationDate: Date().addingTimeInterval(300)])
            await UIApplication.shared.open(u)
        } else {
            instaShare = ShareImage(image: img)
        }
    }

    @ViewBuilder private func base(_ size: CGSize) -> some View {
        switch media {
        case .photo(let i):
            StoryPlacedPhoto(image: preview ?? i, transform: st.media, size: size)
        case .video(let url):
            if let player {
                StoryPlacedVideo(player: player, videoSize: videoSize, transform: st.media, size: size)
                    .task(id: url) {
                        let a = AVURLAsset(url: url)
                        if let t = try? await a.loadTracks(withMediaType: .video).first,
                           let n = try? await t.load(.naturalSize), let tr = try? await t.load(.preferredTransform) {
                            let r = n.applying(tr)
                            videoSize = CGSize(width: abs(r.width), height: abs(r.height))
                        }
                    }
                    .brightness(st.adjust.brightness * 0.22)
                    .contrast(1 + st.adjust.contrast * 0.35 + st.adjust.enhance * 0.1)
                    .saturation(1 + st.adjust.saturation * 0.8 + st.adjust.enhance * 0.3)
            } else { Color.black }
        }
    }

    private func refreshPreview() async {
        guard case .photo(let i) = media else { return }
        if st.adjust.isIdentity { preview = nil; return }
        try? await Task.sleep(for: .milliseconds(60))
        guard !Task.isCancelled else { return }
        let small = i.oxResized(maxSide: 1200)
        let a = st.adjust
        let out = await Task.detached(priority: .userInitiated) { a.apply(small) }.value
        if !Task.isCancelled { preview = out }
    }

    // MARK: звук
    private func startAudio() {
        guard let a = st.audio else { return }
        audioPlayer?.pause()
        let p = AVPlayer(url: a.url)
        p.isMuted = st.muted
        audioPlayer = p
        if isVideo { player?.isMuted = true; st.muted = false }
        restartAudio()
    }

    private func restartAudio() {
        guard let a = st.audio, let p = audioPlayer else { return }
        p.seek(to: CMTime(seconds: a.start, preferredTimescale: 600))
        if !st.paused { p.play() }
        // зацикливаем выбранный кусок
        let token = a.start
        Task {
            while let cur = st.audio, cur.start == token, audioPlayer === p {
                try? await Task.sleep(for: .milliseconds(250))
                if p.currentTime().seconds >= token + cur.length {
                    await p.seek(to: CMTime(seconds: token, preferredTimescale: 600))
                    if !st.paused { p.play() }
                }
            }
        }
    }

    // MARK: нижняя панель (как в Telegram)
    @ViewBuilder private var bottomBar: some View {
        switch st.mode {
        case .none:
            HStack(spacing: 8) {
                circleButton("chevron.left") { onBack() }
                HStack(spacing: 0) {
                    toolButton("pencil.tip.crop.circle", "Рисунок") { startDraw() }
                    toolButton("character.textbox", "Текст", plus: true) { addText() }
                    toolButton("face.smiling", "Стикеры", plus: true) { stickers = true }
                    toolButton("slider.horizontal.3", "Настройки") { adjustBackup = st.adjust; withAnimation(.smooth) { st.mode = .adjust } }
                }
                .padding(.horizontal, 4).padding(.vertical, 2)
                .background(Color(white: 0.16), in: Capsule())
                .overlay(Capsule().stroke(.white.opacity(0.08), lineWidth: 1))
                Spacer(minLength: 0)
                Button { Task { await finish() } } label: {
                    // загрузка прямо в кнопке, без затемнения всего экрана
                    OxBusyLabel(busy: exporting, tint: .white) {
                        HStack(spacing: 5) {
                            Text("ДАЛЕЕ").font(.system(size: 17, weight: .heavy)).lineLimit(1).fixedSize()
                            Image(systemName: "chevron.right").font(.system(size: 15, weight: .heavy))
                        }
                    }
                    .foregroundStyle(.white)
                    .padding(.horizontal, 15).frame(height: 48)
                    .background(Self.blue, in: Capsule())
                    .contentShape(Capsule())
                }
                .layoutPriority(2)
                .disabled(exporting)
            }
        case .draw:
            HStack(spacing: 12) {
                circleButton("xmark") {
                    if let b = drawBackup { st.drawing = b }
                    withAnimation(.smooth) { st.mode = .none }
                }
                HStack(spacing: 2) {
                    segment("Рисунок", on: true) {}
                    segment("Стикеры", on: false) { withAnimation(.smooth) { st.mode = .none }; stickers = true }
                    segment("Текст", on: false) { withAnimation(.smooth) { st.mode = .none }; addText() }
                }
                .padding(4)
                .glassEffect(.regular, in: .capsule)
                Spacer(minLength: 0)
                doneButton { withAnimation(.smooth) { st.mode = .none } }
            }
        case .adjust:
            HStack {
                circleButton("xmark") {
                    if let b = adjustBackup { st.adjust = b }
                    withAnimation(.smooth) { st.mode = .none }
                }
                Spacer()
                Button("Сбросить") { withAnimation { st.adjust = StoryAdjust() } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(.white.opacity(0.8))
                Spacer()
                doneButton { withAnimation(.smooth) { st.mode = .none } }
            }
        case .text:
            EmptyView()
        }
    }

    private func toolButton(_ icon: String, _ label: String, plus: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 22, weight: .regular)).foregroundStyle(.white)
                .overlay(alignment: .bottomLeading) {
                    if plus {
                        Image(systemName: "plus").font(.system(size: 11, weight: .bold)).foregroundStyle(.white)
                            .padding(1.5)
                            .background(Color(white: 0.16), in: Circle())
                            .offset(x: -6, y: 5)
                    }
                }
                .frame(width: 44, height: 46).contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }

    private func circleButton(_ icon: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: icon).font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 48, height: 48)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .circle)
    }

    private func doneButton(_ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Image(systemName: "checkmark").font(.system(size: 20, weight: .semibold)).foregroundStyle(.white)
                .frame(width: 52, height: 52)
                .background(Self.blue, in: Circle())
        }
        .buttonStyle(.plain)
    }

    private func segment(_ t: String, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 14).frame(height: 40)
                .background(on ? Color.white.opacity(0.16) : .clear, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    // MARK: рисование
    private func startDraw() {
        drawBackup = st.drawing
        st.undo = []
        if st.tool == .crayon || st.tool == .arrow { st.tool = .pen }
        withAnimation(.smooth) { st.mode = .draw }
    }

    @ViewBuilder private func drawChrome(_ size: CGSize) -> some View {
        ZStack {
            // сверху: отменить / очистить
            HStack {
                Button {
                    if let last = st.undo.popLast() { st.drawing = last; Haptic.tap(.soft) }
                } label: {
                    Image(systemName: "arrow.uturn.backward").font(.headline).foregroundStyle(.white).frame(width: 46, height: 46)
                }
                .glassEffect(.regular.interactive(), in: .circle)
                .opacity(st.undo.isEmpty ? 0.45 : 1)
                Spacer()
                Button {
                    guard !st.drawing.strokes.isEmpty else { return }
                    st.undo.append(st.drawing)
                    st.drawing = PKDrawing()
                    Haptic.tap(.rigid)
                } label: {
                    Text("Очистить всё").font(.subheadline.weight(.semibold)).foregroundStyle(.white)
                        .padding(.horizontal, 16).frame(height: 44)
                }
                .glassEffect(.regular.interactive(), in: .capsule)
                .opacity(st.drawing.strokes.isEmpty ? 0.45 : 1)
            }
            .padding(.horizontal, 14)
            .padding(.top, 12)
            .frame(maxHeight: .infinity, alignment: .top)

            // слева: толщина
            StoryWidthSlider(value: $st.width, color: st.color)
                .frame(width: 34, height: min(280, size.height * 0.42))
                .frame(maxWidth: .infinity, alignment: .leading)

            // снизу: «настоящие» маркеры, как в Telegram
            VStack(spacing: 12) {
                HStack(alignment: .bottom, spacing: 0) {
                    ColorPicker("", selection: $st.color, supportsOpacity: true)
                        .labelsHidden()
                        .scaleEffect(1.25)
                        .frame(width: 44, height: 44)
                    Spacer(minLength: 4)
                    ForEach([StoryTool.pen, .pencil, .marker, .eraser, .liner]) { t in
                        Button {
                            withAnimation(.spring(duration: 0.3, bounce: 0.35)) { st.tool = t }
                            Haptic.tap(.soft)
                        } label: {
                            // инструмент длиннее окна: выбранный выезжает вверх, низ не отрывается
                            StoryPenTool(tool: t, color: st.color, width: st.width)
                                .frame(width: 46)
                                .offset(y: st.tool == t ? 0 : 34)
                                .frame(width: 50, height: 118, alignment: .top)
                                .clipped()
                                .mask(LinearGradient(stops: [.init(color: .black, location: 0), .init(color: .black, location: 0.72), .init(color: .clear, location: 1)], startPoint: .top, endPoint: .bottom))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(t.title)
                    }
                    Spacer(minLength: 4)
                    Menu {
                        ForEach(StoryShapeKind.allCases) { s in
                            Button { addShape(s) } label: { Label(s.title, systemImage: s.icon) }
                        }
                    } label: {
                        Image(systemName: "plus").accessibilityLabel("Добавить").font(.system(size: 18, weight: .semibold)).foregroundStyle(.white)
                            .frame(width: 36, height: 36).background(.white.opacity(0.22), in: Circle())
                    }
                    .frame(width: 44, height: 44)
                }
                HStack(spacing: 0) {
                    ForEach([0xF2584D, 0xF2973A, 0xF7D54A, 0x5DC66B, 0x8AE3DE, 0x3B82F6, 0xB061EE, 0xFFFFFF], id: \.self) { c in
                        let col = Color(hex: UInt32(c))
                        let on = st.color.hexKey == col.hexKey
                        Button {
                            st.color = col
                            if st.tool == .eraser { st.tool = .pen }
                            Haptic.tap(.soft)
                        } label: {
                            ZStack {
                                Circle().fill(col).frame(width: on ? 22 : 34, height: on ? 22 : 34)
                                if on { Circle().stroke(col, lineWidth: 3.5).frame(width: 34, height: 34) }
                            }
                            .frame(maxWidth: .infinity)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 14)
            .padding(.top, 40)
            .background(LinearGradient(colors: [.clear, .black.opacity(0.65)], startPoint: .top, endPoint: .bottom))
            .frame(maxHeight: .infinity, alignment: .bottom)
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
    }

    private func addShape(_ s: StoryShapeKind) {
        var o = StoryOverlay(kind: .shape)
        o.shape = s
        o.color = st.color
        st.add(o)
        withAnimation(.smooth) { st.mode = .none }
    }

    // MARK: текст
    private func addText() {
        var o = StoryOverlay(kind: .text)
        o.color = .white
        o.style = .filled
        st.overlays.append(o)
        st.editing = o.id
    }

    // MARK: настройки
    private var adjustPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            adjRow("Улучшение", $st.adjust.enhance, 0...1)
            adjRow("Яркость", $st.adjust.brightness, -1...1)
            adjRow("Контраст", $st.adjust.contrast, -1...1)
            adjRow("Насыщенность", $st.adjust.saturation, -1...1)
            adjRow("Тепло", $st.adjust.warmth, -1...1)
        }
        .padding(18)
        .background(Color(white: 0.1).opacity(0.94), in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .padding(.horizontal, 8)
        .padding(.bottom, 6)
    }

    private func adjRow(_ t: String, _ v: Binding<Double>, _ r: ClosedRange<Double>) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(v.wrappedValue == 0 ? .white.opacity(0.6) : .white)
                Spacer()
                if v.wrappedValue != 0 {
                    Text(String(format: "%+.2f", v.wrappedValue)).font(.subheadline.monospacedDigit().weight(.semibold)).foregroundStyle(Color(hex: 0xF7D54A))
                }
            }
            Slider(value: v, in: r).tint(Color(hex: 0xF7D54A))
        }
    }

    // MARK: сохранить в «Фото»
    private func saveToPhotos() async {
        let size = st.canvas
        guard size.width > 1 else { return }
        var img: UIImage?
        switch media {
        case .photo(let i):
            let r = ImageRenderer(content: StoryRenderLayer(state: st, base: st.adjust.apply(i.oxResized(maxSide: 2200)), size: size))
            r.scale = 1080 / size.width
            img = r.uiImage
        case .video:
            OxAlert.show(icon: "info.circle", title: "Видео сохранится после публикации")
            return
        }
        guard let img else { return }
        UIImageWriteToSavedPhotosAlbum(img, nil, nil, nil)
        Haptic.success()
        withAnimation { savedToast = true }
        try? await Task.sleep(for: .seconds(1.6))
        withAnimation { savedToast = false }
    }

    // MARK: готово → экспорт
    private func areas(_ size: CGSize) -> [[String: Any]] {
        st.overlays.compactMap { o in
            let s = st.sizes[o.id] ?? CGSize(width: 160, height: 60)
            let w = s.width * o.scale / size.width, h = s.height * o.scale / size.height
            return o.area(rect: CGRect(x: o.center.x - w / 2, y: o.center.y - h / 2, width: w, height: h))
        }
    }

    private func finish() async {
        st.editing = nil
        st.reactionPicker = nil
        audioPlayer?.pause()
        let size = st.canvas
        guard size.width > 1 else { return }
        var linkPost: Int?
        var linkRect: CGRect?
        if let card = st.overlays.last(where: { $0.kind == .post }), let p = card.post {
            linkPost = p.postId
            let cs = st.sizes[card.id] ?? CGSize(width: StoryPostCard.width, height: StoryPostCard.estimatedHeight(p))
            let w = cs.width * card.scale / size.width
            let h = cs.height * card.scale / size.height
            linkRect = CGRect(x: card.center.x - w / 2, y: card.center.y - h / 2, width: w, height: h)
        }
        let zones = areas(size)
        guard st.hasEdits || st.audio != nil else {
            onNext(StoryExport(media: media, linkPost: linkPost, linkRect: linkRect, areas: zones))
            return
        }
        exporting = true
        defer { exporting = false }
        switch media {
        case .photo(let img):
            let base = st.adjust.apply(img.oxResized(maxSide: 2200))
            let r = ImageRenderer(content: StoryRenderLayer(state: st, base: base, size: size))
            r.scale = 1080 / size.width
            r.isOpaque = true
            guard let out = r.uiImage else { OxAlert.error("Не удалось подготовить историю"); return }
            if let a = st.audio {
                // фото + звук → видео из кадра с музыкой
                guard let still = await StoryVideoBurn.still(out, seconds: a.length),
                      let v = await StoryVideoBurn.export(url: still, overlay: nil, adjust: StoryAdjust(), canvas: size, audio: a) else {
                    OxAlert.error("Не удалось добавить звук"); return
                }
                onNext(StoryExport(media: .video(v), linkPost: linkPost, linkRect: linkRect, areas: zones))
            } else {
                onNext(StoryExport(media: .photo(out), linkPost: linkPost, linkRect: linkRect, areas: zones))
            }
        case .video(let url):
            var overlay: UIImage?
            if !st.overlays.isEmpty || !st.drawing.strokes.isEmpty {
                let r = ImageRenderer(content: StoryRenderLayer(state: st, base: nil, size: size))
                r.scale = 1080 / size.width
                r.isOpaque = false
                overlay = r.uiImage
            }
            if let out = await StoryVideoBurn.export(url: url, overlay: overlay, adjust: st.adjust, canvas: size, audio: st.audio, place: st.media) {
                onNext(StoryExport(media: .video(out), linkPost: linkPost, linkRect: linkRect, areas: zones))
            } else {
                OxAlert.error("Не удалось обработать видео")
            }
        }
    }
}

extension Color {
    /// ключ цвета для сравнения (Color == сравнивает «по-своему»)
    var hexKey: Int {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return Int(r * 255) << 16 | Int(g * 255) << 8 | Int(b * 255)
    }
}

// MARK: - Слой для рендера (без интерактива)

struct StoryRenderLayer: View {
    let state: StoryEditState
    let base: UIImage?
    let size: CGSize

    var body: some View {
        ZStack {
            if let base {
                StoryPlacedPhoto(image: base, transform: state.media, size: size)
            }
            if !state.drawing.strokes.isEmpty {
                Image(uiImage: state.drawing.image(from: CGRect(origin: .zero, size: size), scale: 3))
                    .resizable()
                    .frame(width: size.width, height: size.height)
            }
            ForEach(state.overlays) { o in
                StoryOverlayContent(o: o)
                    .scaleEffect(o.scale)
                    .rotationEffect(.degrees(o.angle))
                    .position(x: o.center.x * size.width, y: o.center.y * size.height)
            }
        }
        .frame(width: size.width, height: size.height)
        .clipped()
        .environment(\.colorScheme, .dark)
    }
}

// MARK: - Наложение: содержимое

struct StoryOverlayContent: View {
    let o: StoryOverlay

    var body: some View {
        switch o.kind {
        case .text: textView
        case .emoji: Text(o.emoji).font(.system(size: 96))
        case .image:
            if let i = o.image {
                Image(uiImage: i).resizable().scaledToFit()
                    .frame(width: 190, height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
            }
        case .shape: StoryShapeView(kind: o.shape, color: o.color)
        case .post: if let p = o.post { StoryPostCard(data: p) }
        case .link: StoryChip(icon: "link", text: o.text.isEmpty ? (URL(string: o.url)?.host() ?? o.url) : o.text, variant: o.variant)
        case .geo: StoryChip(icon: "mappin.and.ellipse", text: o.text, variant: o.variant)
        case .weather: StoryWeatherChip(temp: o.temp, code: o.wcode, day: o.day, variant: o.variant)
        case .reaction: StoryReactionBubble(emoji: o.emoji)
        case .widget: if let d = o.wdata { StoryWidgetView(kind: o.widget, d: d, variant: o.variant) }
        }
    }

    @ViewBuilder private var textView: some View {
        let t = o.text.isEmpty ? " " : o.text
        let base = Text(t).font(o.font.font(34)).multilineTextAlignment(o.align)
        switch o.style {
        case .plain:
            base.foregroundStyle(o.color).shadow(color: .black.opacity(0.45), radius: 3, y: 1)
        case .filled:
            base.foregroundStyle(o.color.isLight ? Color.black : Color.white)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(o.color, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .soft:
            base.foregroundStyle(o.color)
                .padding(.horizontal, 12).padding(.vertical, 6)
                .background(Color.black.opacity(0.45), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        case .outline:
            let edge = o.color.isLight ? Color.black : Color.white
            base.foregroundStyle(o.color)
                .shadow(color: edge, radius: 0, x: 1.5, y: 1.5)
                .shadow(color: edge, radius: 0, x: -1.5, y: -1.5)
                .shadow(color: edge, radius: 0, x: 1.5, y: -1.5)
                .shadow(color: edge, radius: 0, x: -1.5, y: 1.5)
        }
    }
}

extension Color {
    /// светлый цвет — на нём нужен тёмный текст
    var isLight: Bool {
        var r: CGFloat = 0, g: CGFloat = 0, b: CGFloat = 0, a: CGFloat = 0
        UIColor(self).getRed(&r, green: &g, blue: &b, alpha: &a)
        return (0.299 * r + 0.587 * g + 0.114 * b) > 0.62
    }
}

extension UIImage {
    func oxResized(maxSide: CGFloat) -> UIImage {
        let m = max(size.width, size.height)
        guard m > maxSide else { return self }
        let k = maxSide / m
        let s = CGSize(width: size.width * k, height: size.height * k)
        let f = UIGraphicsImageRendererFormat.default()
        f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { _ in draw(in: CGRect(origin: .zero, size: s)) }
    }
}

struct StarShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        let c = CGPoint(x: r.midX, y: r.midY)
        let R = min(r.width, r.height) / 2, rr = R * 0.45
        for i in 0..<10 {
            let a = Double(i) * .pi / 5 - .pi / 2
            let rad = i.isMultiple(of: 2) ? R : rr
            let pt = CGPoint(x: c.x + CGFloat(cos(a)) * rad, y: c.y + CGFloat(sin(a)) * rad)
            i == 0 ? p.move(to: pt) : p.addLine(to: pt)
        }
        p.closeSubpath()
        return p
    }
}

struct StoryArrowShape: Shape {
    func path(in r: CGRect) -> Path {
        var p = Path()
        p.move(to: CGPoint(x: r.minX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.move(to: CGPoint(x: r.maxX - r.height * 0.6, y: r.minY))
        p.addLine(to: CGPoint(x: r.maxX, y: r.midY))
        p.addLine(to: CGPoint(x: r.maxX - r.height * 0.6, y: r.maxY))
        return p
    }
}

struct StoryShapeView: View {
    let kind: StoryShapeKind
    let color: Color
    var body: some View {
        let st = StrokeStyle(lineWidth: 6, lineCap: .round, lineJoin: .round)
        switch kind {
        case .rect: RoundedRectangle(cornerRadius: 10).stroke(color, style: st).frame(width: 170, height: 120)
        case .ellipse: Ellipse().stroke(color, style: st).frame(width: 170, height: 120)
        case .bubble:
            Image(systemName: "bubble.left").font(.system(size: 130, weight: .regular)).foregroundStyle(color)
        case .star: StarShape().stroke(color, style: st).frame(width: 140, height: 140)
        case .arrow: StoryArrowShape().stroke(color, style: st).frame(width: 170, height: 50)
        }
    }
}

// MARK: - Карточка ветки в истории (как в Threads)

struct StoryPostCard: View {
    let data: StoryPostCardData
    static let width: CGFloat = 290

    static func estimatedHeight(_ d: StoryPostCardData) -> CGFloat {
        var h: CGFloat = 16 + 40 + 10      // отступ + шапка
        if !d.text.isEmpty { h += min(5, CGFloat(d.text.count / 34 + 1)) * 21 + 8 }
        if d.photo != nil { h += 260 + 8 }
        h += 30 + 16                        // кнопки + отступ
        return h
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Group {
                    if let a = data.avatar { Image(uiImage: a).resizable().scaledToFill() }
                    else { Circle().fill(Color.lime).overlay(Text(String(data.author.prefix(1))).font(.headline).foregroundStyle(Color.onLime)) }
                }
                .frame(width: 36, height: 36)
                .clipShape(Circle())
                Text(data.author).font(.system(size: 15, weight: .semibold)).foregroundStyle(.black).lineLimit(1)
                if data.seal { OxionSeal(size: 15) }
                Spacer(minLength: 0)
                FlameMark(size: 22)
            }
            if !data.text.isEmpty {
                Text(data.text).font(.system(size: 15)).foregroundStyle(.black.opacity(0.85)).lineLimit(5)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let ph = data.photo {
                Image(uiImage: ph).resizable().scaledToFill()
                    .frame(width: Self.width - 32, height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
            }
            HStack(spacing: 22) {
                Image(systemName: "heart"); Image(systemName: "bubble.right"); Image(systemName: "arrow.2.squarepath"); Image(systemName: "paperplane")
            }
            .font(.system(size: 16)).foregroundStyle(.black.opacity(0.6))
        }
        .padding(16)
        .frame(width: Self.width, alignment: .leading)
        .background(Color(white: 0.97), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.25), radius: 18, y: 8)
    }

    /// Готовим данные: аватар и первое фото загружаем заранее (рендер картинки не ждёт сеть)
    static func make(from p: Post) async -> StoryPostCardData {
        async let av = load(API.media(p.author.photo))
        async let ph = load(p.photos?.first.flatMap { API.media($0) })
        return StoryPostCardData(postId: p.id, author: p.author.name ?? "OXION", avatar: await av,
                                 text: RichText.plain(p.text ?? ""), photo: await ph, seal: p.author.official != nil)
    }

    private static func load(_ u: URL?) async -> UIImage? {
        guard let u, let (d, _) = try? await URLSession.shared.data(from: u) else { return nil }
        return UIImage(data: d)
    }

    /// Фон истории для ветки
    static func background() -> UIImage {
        let s = CGSize(width: 1080, height: 1920)
        let f = UIGraphicsImageRendererFormat.default(); f.scale = 1
        return UIGraphicsImageRenderer(size: s, format: f).image { ctx in
            let cs = CGColorSpaceCreateDeviceRGB()
            let colors = [UIColor(red: 0.07, green: 0.08, blue: 0.08, alpha: 1).cgColor,
                          UIColor(red: 0.16, green: 0.24, blue: 0.05, alpha: 1).cgColor,
                          UIColor(red: 0.70, green: 0.93, blue: 0.22, alpha: 1).cgColor] as CFArray
            if let g = CGGradient(colorsSpace: cs, colors: colors, locations: [0, 0.6, 1]) {
                ctx.cgContext.drawLinearGradient(g, start: .zero, end: CGPoint(x: s.width, y: s.height), options: [])
            }
        }
    }
}

// MARK: - Наложение: перетаскивание, масштаб, поворот, удаление в корзину

struct StoryOverlayItem: View {
    @Binding var o: StoryOverlay
    let state: StoryEditState
    let size: CGSize

    /// сдвиг пальцем с учётом «магнита»
    @State private var live: CGSize = .zero
    @GestureState private var mag: CGFloat = 1
    @State private var rotLive: Double = 0

    var body: some View {
        let active = state.dragging == o.id
        StoryOverlayContent(o: o)
            .onGeometryChange(for: CGSize.self) { $0.size } action: { state.sizes[o.id] = $0 }
            .overlay {
                // рамка выделения с «ручками», как в Telegram
                if active && !state.overTrash {
                    let lw = 1.5 / max(0.3, o.scale * mag)
                    RoundedRectangle(cornerRadius: 10 / max(0.3, o.scale), style: .continuous)
                        .stroke(.white, style: StrokeStyle(lineWidth: lw, dash: [6 / max(0.3, o.scale), 4 / max(0.3, o.scale)]))
                        .padding(-8 / max(0.3, o.scale))
                        .overlay(alignment: .leading) { handle.offset(x: -8 / max(0.3, o.scale) - 5) }
                        .overlay(alignment: .trailing) { handle.offset(x: 8 / max(0.3, o.scale) + 5) }
                        .allowsHitTesting(false)
                }
            }
            .overlay(alignment: .top) {
                if o.kind == .reaction && state.reactionPicker == o.id {
                    StoryReactionPicker { e in
                        o.emoji = e
                        state.reactionPicker = nil
                    }
                    .fixedSize()
                    .offset(y: -64)
                    .scaleEffect(1 / max(0.3, o.scale))
                }
            }
            .scaleEffect(o.scale * mag)
            .rotationEffect(.degrees(o.angle + rotLive))
            .position(x: o.center.x * size.width + live.width, y: o.center.y * size.height + live.height)
            .opacity(active && state.overTrash ? 0.4 : 1)
            .gesture(
                SimultaneousGesture(
                    // порог 4 pt: иначе лёгкое касание считается перетаскиванием и тап не срабатывает
                    DragGesture(minimumDistance: 4)
                        .onChanged { v in
                            if state.dragging != o.id { state.dragging = o.id; state.bringToFront(o.id) }
                            live = snap(v.translation)
                            let y = o.center.y * size.height + v.translation.height
                            let over = y > size.height - 90 && abs(o.center.x * size.width + v.translation.width - size.width / 2) < 90
                            if over != state.overTrash { state.overTrash = over; if over { Haptic.tap(.medium) } }
                        }
                        .onEnded { _ in
                            if state.overTrash {
                                state.remove(o.id)
                            } else {
                                o.center.x = min(1.1, max(-0.1, o.center.x + live.width / size.width))
                                o.center.y = min(1.1, max(-0.1, o.center.y + live.height / size.height))
                            }
                            live = .zero
                            state.dragging = nil
                            state.overTrash = false
                            state.guides = []
                        },
                    SimultaneousGesture(
                        MagnifyGesture()
                            .updating($mag) { v, s, _ in s = v.magnification }
                            .onEnded { v in o.scale = min(6, max(0.25, o.scale * v.magnification)) },
                        RotateGesture()
                            .onChanged { v in rotLive = snapAngle(o.angle + v.rotation.degrees) - o.angle }
                            .onEnded { _ in
                                o.angle += rotLive
                                rotLive = 0
                            }
                    )
                )
            )
            .onTapGesture {
                switch o.kind {
                case .text: state.editing = o.id
                case .link, .geo, .weather, .widget:
                    withAnimation(.spring(duration: 0.25)) { o.variant = (o.variant + 1) % 3 }
                    Haptic.tap(.soft)
                case .reaction:
                    withAnimation(.spring(duration: 0.3, bounce: 0.3)) { state.reactionPicker = state.reactionPicker == o.id ? nil : o.id }
                default: break
                }
            }
    }

    private var handle: some View {
        Circle().fill(.white).frame(width: 10, height: 10)
            .overlay(Circle().stroke(Color(hex: 0x3478F6), lineWidth: 2))
            .scaleEffect(1 / max(0.3, o.scale * mag))
    }

    /// «Магнит»: центр элемента липнет к центру экрана (по горизонтали и вертикали),
    /// левый/правый край — к краям безопасной зоны. Показываем направляющие и даём лёгкий отклик.
    private func snap(_ t: CGSize) -> CGSize {
        let W = size.width, H = size.height
        let sz = state.sizes[o.id] ?? CGSize(width: 120, height: 60)
        let hw = sz.width * o.scale * mag / 2
        let threshold: CGFloat = 9
        let inset = StoryGuide.inset
        var x = o.center.x * W + t.width
        var y = o.center.y * H + t.height
        var g: Set<StoryGuide> = []
        if abs(x - W / 2) < threshold { x = W / 2; g.insert(.centerX) }
        else if abs((x - hw) - inset) < threshold { x = inset + hw; g.insert(.left) }
        else if abs((x + hw) - (W - inset)) < threshold { x = W - inset - hw; g.insert(.right) }
        if abs(y - H / 2) < threshold { y = H / 2; g.insert(.centerY) }
        if g != state.guides {
            if !g.subtracting(state.guides).isEmpty { UIImpactFeedbackGenerator(style: .light).impactOccurred(intensity: 0.7) }
            state.guides = g
        }
        return CGSize(width: x - o.center.x * W, height: y - o.center.y * H)
    }

    /// поворот липнет к 0°/90°/180°/270°
    private func snapAngle(_ a: Double) -> Double {
        let n = (a / 90).rounded() * 90
        if abs(a - n) < 4 {
            if !state.angleSnapped { state.angleSnapped = true; UIImpactFeedbackGenerator(style: .light).impactOccurred() }
            return n
        }
        state.angleSnapped = false
        return a
    }
}

enum StoryGuide: Hashable {
    case centerX, centerY, left, right
    static let inset: CGFloat = 14
}

/// Тонкие направляющие «магнита» на холсте
struct StoryGuidesView: View {
    let guides: Set<StoryGuide>
    let size: CGSize
    var body: some View {
        ZStack {
            ForEach(Array(guides), id: \.self) { g in
                switch g {
                case .centerX: line(vertical: true).position(x: size.width / 2, y: size.height / 2)
                case .left: line(vertical: true).position(x: StoryGuide.inset, y: size.height / 2)
                case .right: line(vertical: true).position(x: size.width - StoryGuide.inset, y: size.height / 2)
                case .centerY: line(vertical: false).position(x: size.width / 2, y: size.height / 2)
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .allowsHitTesting(false)
        .animation(.easeOut(duration: 0.12), value: guides)
    }
    private func line(vertical: Bool) -> some View {
        Rectangle().fill(Color(hex: 0x5AC8FA).opacity(0.9))
            .frame(width: vertical ? 1 : size.width, height: vertical ? size.height : 1)
            .shadow(color: .black.opacity(0.3), radius: 1)
            .transition(.opacity)
    }
}

// MARK: - Редактирование текста

struct StoryTextEditor: View {
    let state: StoryEditState
    @FocusState private var focus: Bool
    @State private var emojis = false
    @State private var backup: StoryOverlay?

    private var index: Int? { state.overlays.firstIndex { $0.id == state.editing } }

    var body: some View {
        if let i = index {
            let o = state.overlays[i]
            ZStack {
                Color.black.opacity(0.55).ignoresSafeArea()
                    .onTapGesture { close() }
                VStack {
                    HStack {
                        Button { cancel() } label: {
                            Image(systemName: "xmark").accessibilityLabel("Закрыть").font(.headline).foregroundStyle(.white).frame(width: 44, height: 44)
                        }
                        .glassEffect(.regular.interactive(), in: .circle)
                        Spacer()
                        Button { close() } label: {
                            Image(systemName: "checkmark").accessibilityLabel("Готово").font(.headline.bold()).foregroundStyle(.white)
                                .frame(width: 44, height: 44).background(StoryEditorView.blue, in: Circle())
                        }
                    }
                    .padding(.horizontal, 16)
                    Spacer()
                    TextField("", text: Binding(get: { state.overlays[safe: i]?.text ?? "" },
                                                set: { v in if state.overlays.indices.contains(i) { state.overlays[i].text = v } }),
                              axis: .vertical)
                        .focused($focus)
                        .font(o.font.font(34 * min(2.4, max(0.5, o.scale))))
                        .multilineTextAlignment(o.align)
                        .foregroundStyle(o.style == .filled ? (o.color.isLight ? Color.black : Color.white) : o.color)
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(bg(o), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, 24)
                    Spacer()
                    if emojis {
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHGrid(rows: [GridItem(.fixed(40)), GridItem(.fixed(40))], spacing: 4) {
                                ForEach(StoryEmoji.all.prefix(160), id: \.self) { e in
                                    Button { mutate { $0.text += e } } label: { Text(e).font(.system(size: 30)) }
                                        .buttonStyle(.plain)
                                }
                            }
                            .padding(.horizontal, 12)
                        }
                        .frame(height: 88)
                        .transition(.move(edge: .bottom).combined(with: .opacity))
                    }
                    // панель над клавиатурой: цвет, стиль, выравнивание, шрифт
                    HStack(spacing: 16) {
                        ColorPicker("", selection: Binding(get: { o.color }, set: { c in mutate { $0.color = c } }), supportsOpacity: false)
                            .labelsHidden()
                        Button { mutate { $0.style = StoryTextStyle(rawValue: ($0.style.rawValue + 1) % 4) ?? .plain } } label: {
                            Text("A").font(.system(size: 20, weight: .heavy))
                                .foregroundStyle(o.style == .filled ? Color.black : .white)
                                .frame(width: 38, height: 38)
                                .background(o.style == .filled ? Color.white : (o.style == .soft ? Color.white.opacity(0.25) : .clear),
                                            in: RoundedRectangle(cornerRadius: 9))
                                .overlay(RoundedRectangle(cornerRadius: 9).stroke(.white, lineWidth: o.style == .outline ? 2 : 0))
                        }
                        Button {
                            mutate { $0.align = $0.align == .center ? .leading : ($0.align == .leading ? .trailing : .center) }
                        } label: {
                            Image(systemName: o.align == .center ? "text.aligncenter" : (o.align == .leading ? "text.alignleft" : "text.alignright"))
                                .font(.title3).foregroundStyle(.white).frame(width: 38, height: 38)
                        }
                        Button { withAnimation(.snappy) { emojis.toggle() } } label: {
                            Image(systemName: emojis ? "keyboard" : "face.smiling")
                                .font(.title3).foregroundStyle(.white).frame(width: 38, height: 38)
                        }
                        .accessibilityLabel("Эмодзи")
                        Spacer()
                        Menu {
                            ForEach(StoryFont.allCases) { f in
                                Button { mutate { $0.font = f } } label: { Text(f.title).font(f.font(17)) }
                            }
                        } label: {
                            HStack(spacing: 6) {
                                Text(o.font.title).font(.subheadline.weight(.semibold))
                                Image(systemName: "chevron.up.chevron.down").font(.caption)
                            }
                            .foregroundStyle(.white)
                            .padding(.horizontal, 14).frame(height: 38)
                            .overlay(Capsule().stroke(.white.opacity(0.8), lineWidth: 1.5))
                        }
                    }
                    .buttonStyle(.plain)
                    .padding(.horizontal, 16)
                    .padding(.bottom, 8)
                }
            }
            .overlay(alignment: .leading) {
                // слева: размер текста, как в Telegram
                StoryWidthSlider(value: Binding(get: { (min(2.4, max(0.5, o.scale)) - 0.5) / 1.9 * 38 + 2 },
                                                set: { v in if state.overlays.indices.contains(i) { state.overlays[i].scale = 0.5 + (v - 2) / 38 * 1.9 } }),
                                 color: .white)
                    .frame(width: 34, height: 240)
                    .padding(.leading, 4)
            }
            .onAppear { focus = true; backup = state.overlays[safe: i] }
        }
    }

    private func bg(_ o: StoryOverlay) -> Color {
        switch o.style {
        case .filled: o.color
        case .soft: Color.black.opacity(0.45)
        default: .clear
        }
    }

    private func mutate(_ f: (inout StoryOverlay) -> Void) {
        guard let i = index else { return }
        f(&state.overlays[i])
        Haptic.tap(.soft)
    }

    private func close() {
        if let i = index, state.overlays[i].text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            state.overlays.remove(at: i)
        }
        state.editing = nil
    }

    /// крестик: отменить правку (новый текст — удалить)
    private func cancel() {
        if let i = index, let b = backup, !b.text.isEmpty { state.overlays[i] = b }
        close()
    }
}


// MARK: - Толщина кисти (вертикальный ползунок слева)

struct StoryWidthSlider: View {
    @Binding var value: CGFloat
    let color: Color

    var body: some View {
        GeometryReader { g in
            let h = g.size.height
            let t = (value - 2) / 38            // 2…40 pt
            ZStack(alignment: .top) {
                Path { p in
                    p.move(to: CGPoint(x: g.size.width / 2 - 2, y: h))
                    p.addLine(to: CGPoint(x: g.size.width / 2 + 2, y: h))
                    p.addLine(to: CGPoint(x: g.size.width / 2 + 9, y: 0))
                    p.addLine(to: CGPoint(x: g.size.width / 2 - 9, y: 0))
                    p.closeSubpath()
                }
                .fill(Color.white.opacity(0.35))
                Circle().fill(.white)
                    .frame(width: 26, height: 26)
                    .shadow(radius: 3)
                    .position(x: g.size.width / 2, y: h * (1 - t))
            }
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0).onChanged { v in
                let k = 1 - min(1, max(0, v.location.y / h))
                value = 2 + k * 38
            })
        }
    }
}

// MARK: - Холст PencilKit

struct StoryCanvasView: UIViewRepresentable {
    let state: StoryEditState

    func makeCoordinator() -> Coordinator { Coordinator(state) }

    func makeUIView(context: Context) -> PKCanvasView {
        let v = PKCanvasView()
        v.backgroundColor = .clear
        v.isOpaque = false
        v.drawingPolicy = .anyInput
        v.overrideUserInterfaceStyle = .light      // цвета чернил без инверсии
        v.delegate = context.coordinator
        v.drawing = state.drawing
        v.tool = context.coordinator.tool()
        return v
    }

    func updateUIView(_ v: PKCanvasView, context: Context) {
        let c = context.coordinator
        c.state = state
        if v.drawing != state.drawing {
            c.syncing = true
            v.drawing = state.drawing
            c.syncing = false
        }
        v.tool = c.tool()
    }

    @MainActor final class Coordinator: NSObject, PKCanvasViewDelegate {
        var state: StoryEditState
        var syncing = false
        init(_ s: StoryEditState) { state = s }

        func tool() -> PKTool {
            if state.tool == .eraser { return PKEraserTool(.bitmap, width: state.width * 2) }
            let w = state.tool == .marker ? state.width * 2.2 : state.width
            return PKInkingTool(state.tool.ink, color: UIColor(state.color), width: w)
        }

        func canvasViewDrawingDidChange(_ v: PKCanvasView) {
            guard !syncing else { return }
            var d = v.drawing
            // «Стрелка»: к новой линии дорисовываем наконечник
            if state.tool == .arrow, d.strokes.count > state.drawing.strokes.count, let last = d.strokes.last {
                let pts = last.path.map { $0.location.applying(last.transform) }
                if let end = pts.last, pts.count > 2 {
                    var j = pts.count - 1
                    while j > 0 && hypot(pts[j].x - end.x, pts[j].y - end.y) < 18 { j -= 1 }
                    let dx = end.x - pts[j].x, dy = end.y - pts[j].y
                    let len = max(0.001, hypot(dx, dy))
                    let ux = dx / len, uy = dy / len
                    let L = max(18, state.width * 3)
                    let sz = last.path.last?.size ?? CGSize(width: state.width, height: state.width)
                    for sgn in [1.0, -1.0] {
                        let a = 0.5 * sgn
                        let rx = ux * cos(a) - uy * sin(a), ry = ux * sin(a) + uy * cos(a)
                        let tip = CGPoint(x: end.x - rx * L, y: end.y - ry * L)
                        let path = PKStrokePath(controlPoints: [
                            PKStrokePoint(location: end, timeOffset: 0, size: sz, opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
                            PKStrokePoint(location: CGPoint(x: (end.x + tip.x) / 2, y: (end.y + tip.y) / 2), timeOffset: 0.01, size: sz, opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2),
                            PKStrokePoint(location: tip, timeOffset: 0.02, size: sz, opacity: 1, force: 1, azimuth: 0, altitude: .pi / 2)
                        ], creationDate: Date())
                        d.strokes.append(PKStroke(ink: last.ink, path: path))
                    }
                    syncing = true
                    v.drawing = d
                    syncing = false
                }
            }
            if d != state.drawing {
                state.undo.append(state.drawing)
                if state.undo.count > 40 { state.undo.removeFirst() }
                state.drawing = d
            }
        }
    }
}

// MARK: - Видео: настройки + рисунок/наклейки «впекаются» в кадр

enum StoryVideoBurn {
    /// видео из одного кадра (для фото со звуком)
    static func still(_ img: UIImage, seconds: Double) async -> URL? {
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("story-still-\(UUID().uuidString).mov")
        guard let cg = img.cgImage, let w = try? AVAssetWriter(outputURL: out, fileType: .mov) else { return nil }
        let W = cg.width - cg.width % 2, H = cg.height - cg.height % 2
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: W, AVVideoHeightKey: H])
        let ad = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32ARGB, kCVPixelBufferWidthKey as String: W, kCVPixelBufferHeightKey as String: H])
        guard w.canAdd(input) else { return nil }
        w.add(input)
        guard w.startWriting() else { return nil }
        w.startSession(atSourceTime: .zero)
        var pb: CVPixelBuffer?
        CVPixelBufferCreate(nil, W, H, kCVPixelFormatType_32ARGB, [kCVPixelBufferCGImageCompatibilityKey: true, kCVPixelBufferCGBitmapContextCompatibilityKey: true] as CFDictionary, &pb)
        guard let buf = pb else { return nil }
        CVPixelBufferLockBaseAddress(buf, [])
        if let ctx = CGContext(data: CVPixelBufferGetBaseAddress(buf), width: W, height: H, bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buf),
                               space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipFirst.rawValue) {
            ctx.draw(cg, in: CGRect(x: 0, y: 0, width: W, height: H))
        }
        CVPixelBufferUnlockBaseAddress(buf, [])
        let fps: Int32 = 2
        let frames = max(2, Int(seconds * Double(fps)) + 1)
        for i in 0..<frames {
            while !input.isReadyForMoreMediaData { try? await Task.sleep(for: .milliseconds(5)) }
            ad.append(buf, withPresentationTime: CMTime(value: CMTimeValue(i), timescale: fps))
        }
        input.markAsFinished()
        await w.finishWriting()
        return w.status == .completed ? out : nil
    }

    static func export(url: URL, overlay: UIImage?, adjust: StoryAdjust, canvas: CGSize, audio: StoryAudio? = nil,
                       place: StoryMediaTransform = StoryMediaTransform()) async -> URL? {
        let src = AVURLAsset(url: url)
        guard let track = try? await src.loadTracks(withMediaType: .video).first,
              let nat = try? await track.load(.naturalSize),
              let tr = try? await track.load(.preferredTransform),
              let dur = try? await src.load(.duration) else { return nil }
        // своя сборка: видео + свой звук + выбранный трек
        let comp = AVMutableComposition()
        let length = audio.map { CMTimeMinimum(dur, CMTime(seconds: $0.length, preferredTimescale: 600)) } ?? dur
        let range = CMTimeRange(start: .zero, duration: length)
        guard let vt = comp.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid) else { return nil }
        try? vt.insertTimeRange(range, of: track, at: .zero)
        vt.preferredTransform = tr
        var mixParams: [AVMutableAudioMixInputParameters] = []
        if let at = try? await src.loadTracks(withMediaType: .audio).first,
           let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
            try? ct.insertTimeRange(range, of: at, at: .zero)
            let p = AVMutableAudioMixInputParameters(track: ct); p.setVolume(audio == nil ? 1 : 0.35, at: .zero)
            mixParams.append(p)
        }
        if let a = audio {
            let aa = AVURLAsset(url: a.url)
            if let at = try? await aa.loadTracks(withMediaType: .audio).first,
               let ct = comp.addMutableTrack(withMediaType: .audio, preferredTrackID: kCMPersistentTrackID_Invalid) {
                let ar = CMTimeRange(start: CMTime(seconds: a.start, preferredTimescale: 600), duration: length)
                try? ct.insertTimeRange(ar, of: at, at: .zero)
                let p = AVMutableAudioMixInputParameters(track: ct); p.setVolume(1, at: .zero)
                mixParams.append(p)
            }
        }
        let vs = nat.applying(tr)
        let vw = abs(vs.width), vh = abs(vs.height)
        guard vw > 0, vh > 0 else { return nil }
        // холст показывает видео «заполнением»: s — точек холста на пиксель видео
        let s = max(canvas.width / vw, canvas.height / vh)
        let ox = (canvas.width - vw * s) / 2, oy = (canvas.height - vh * s) / 2
        var ov: CIImage?
        if let overlay, let ci = CIImage(image: overlay) {
            let r = overlay.scale
            let t = CGAffineTransform(scaleX: 1 / (r * s), y: 1 / (r * s))
                .concatenating(CGAffineTransform(translationX: -ox / s, y: -oy / s))
            ov = ci.transformed(by: t)
        }
        let a = adjust
        let overlayImage = ov
        let needsVideoFX = overlayImage != nil || !a.isIdentity
        guard let ex = AVAssetExportSession(asset: comp, presetName: AVAssetExportPresetHighestQuality) else { return nil }
        if !place.isIdentity {
            // видео подвинули/уменьшили/повернули: собираем кадр холста 1080×… с размытым фоном
            let outSize = StoryVideoPlace.render(canvas)
            let fullOverlay = overlay.flatMap { CIImage(image: $0) }.map { o -> CIImage in
                let k = outSize.width / max(1, o.extent.width)
                return o.transformed(by: CGAffineTransform(scaleX: k, y: k))
            }
            guard let vc = try? await AVMutableVideoComposition.videoComposition(with: comp, applyingCIFiltersWithHandler: { req in
                let src = a.apply(req.sourceImage.clampedToExtent()).cropped(to: req.sourceImage.extent)
                var img = StoryVideoPlace.frame(src, m: place, out: outSize)
                if let o = fullOverlay { img = o.composited(over: img).cropped(to: CGRect(origin: .zero, size: outSize)) }
                req.finish(with: img, context: nil)
            }) else { return nil }
            let mvc = vc.mutableCopy() as! AVMutableVideoComposition
            mvc.renderSize = outSize
            ex.videoComposition = mvc
        } else if needsVideoFX {
            guard let vc = try? await AVMutableVideoComposition.videoComposition(with: comp, applyingCIFiltersWithHandler: { req in
                let src = req.sourceImage
                var img = a.apply(src.clampedToExtent()).cropped(to: src.extent)
                if let o = overlayImage { img = o.composited(over: img).cropped(to: src.extent) }
                req.finish(with: img, context: nil)
            }) else { return nil }
            ex.videoComposition = vc
        }
        if !mixParams.isEmpty {
            let mix = AVMutableAudioMix(); mix.inputParameters = mixParams
            ex.audioMix = mix
        }
        let out = FileManager.default.temporaryDirectory.appendingPathComponent("story-edit-\(UUID().uuidString).mp4")
        do {
            try await ex.export(to: out, as: .mp4)
            return out
        } catch {
            return nil
        }
    }
}


struct ShareImage: Identifiable {
    let id = UUID()
    let image: UIImage
}
