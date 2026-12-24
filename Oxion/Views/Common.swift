import SwiftUI

/// Экран загрузки: пока приложение реально загружает профиль — падающий инвентарь с физикой (GearRain.swift)
struct SplashView: View {
    var body: some View {
        GearRainLoadingView()
    }
}

struct FlameMark: View {
    var size: CGFloat = 80
    var body: some View {
        AnimatedFire(size: size * 1.9)
            .frame(width: size * 1.3, height: size * 1.3)
    }
}

/// Живой зелёный огонь OXION — тот же шейдер, что на загрузочном экране PWA (языки пламени, ореол, искры)
struct AnimatedFire: View {
    var size: CGFloat = 120
    /// полный цикл анимации, секунд (как LOOP = 3 в PWA)
    var loop: Double = 3

    var body: some View {
        let live = PowerSaver.allowsNow(.interface)
        TimelineView(.animation(minimumInterval: 1 / 30, paused: !live)) { tl in
            let ph = live ? (tl.date.timeIntervalSinceReferenceDate / loop).truncatingRemainder(dividingBy: 1) : 0.2
            Rectangle()
                .fill(.black)
                .colorEffect(ShaderLibrary.oxFire(.float2(size, size), .float(ph), .float(1),
                                                  .image(Image("fire-tex")), .image(Image("fire-blur"))))
        }
        .frame(width: size, height: size)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct ErrorStateView: View {
    let message: String
    var retry: () -> Void

    var body: some View {
        VStack(spacing: 16) {
            Image(systemName: "wifi.exclamationmark")
                .font(.system(size: 44))
                .foregroundStyle(.secondary)
            Text(message)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Button("Повторить", action: retry)
                .buttonStyle(.glassProminent)
                .controlSize(.regular).lineLimit(1).minimumScaleFactor(0.75)
        }
        .padding(32)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

struct Avatar: View {
    let url: URL?
    let name: String
    var size: CGFloat = 40

    var body: some View {
        OxRemoteImage(url: url) {
            ZStack {
                Circle().fill(Color.lime.opacity(0.18))
                Text(String(name.prefix(1)).uppercased())
                    .font(.system(size: size * 0.42, weight: .bold, design: .rounded))
                    .foregroundStyle(Color.limeInk)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
    }
}

struct RemoteImage: View {
    let url: URL?
    var icon: String = "photo"
    /// true — показать фото целиком (товары), false — заполнить и обрезать края
    var fit: Bool = false
    /// заглушка-«зерно», как в Threads: пока фото грузится, видно мерцающий шум
    var grain: Bool = false
    var onSize: ((CGSize) -> Void)? = nil

    var body: some View {
        OxRemoteImage(url: url, gated: true, fit: fit, onSize: onSize) {
            if grain {
                GrainPlaceholder()
            } else {
                ZStack {
                    Rectangle().fill(Color.primary.opacity(0.06))
                    Image(systemName: icon)
                        .font(.title)
                        .foregroundStyle(Color.lime.opacity(0.7))
                }
            }
        }
    }
}

/// Мягкая серая заглушка с мерцающим зерном
struct GrainPlaceholder: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        TimelineView(.animation(minimumInterval: 1 / 10, paused: reduceMotion)) { ctx in
            Canvas { g, size in
                g.fill(Path(CGRect(origin: .zero, size: size)),
                       with: .linearGradient(Gradient(colors: [Color(white: 0.55, opacity: 0.22), Color(white: 0.4, opacity: 0.16)]),
                                             startPoint: .zero, endPoint: CGPoint(x: size.width, y: size.height)))
                // зерно: точки меняются 10 раз в секунду — получается живой «снег»
                var rng = SplitMix(seed: UInt64(ctx.date.timeIntervalSinceReferenceDate * 10))
                let n = Int(size.width * size.height / 260)
                for _ in 0..<min(n, 1400) {
                    let x = Double(rng.next() % 10_000) / 10_000 * size.width
                    let y = Double(rng.next() % 10_000) / 10_000 * size.height
                    let a = Double(rng.next() % 100) / 100 * 0.55
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y, width: 1.2, height: 1.2)), with: .color(.white.opacity(a)))
                }
            }
        }
        .accessibilityHidden(true)
    }
}

/// Простой предсказуемый генератор случайных чисел (без аллокаций)
struct SplitMix {
    var state: UInt64
    init(seed: UInt64) { state = seed &+ 0x9E37_79B9_7F4A_7C15 }
    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}

/// Текст поста «проявляется» из пыли при первом показе, как в Threads (один раз за запуск на пост)
struct DustReveal: ViewModifier {
    let key: Int
    @MainActor static var seen = Set<Int>()
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var p: CGFloat

    init(key: Int) {
        self.key = key
        _p = State(initialValue: MainActor.assumeIsolated { DustReveal.seen.contains(key) } ? 1 : 0)
    }

    func body(content: Content) -> some View {
        content
            .opacity(reduceMotion ? 1 : 0.1 + 0.9 * p)
            .blur(radius: reduceMotion ? 0 : (1 - p) * 4)
            .overlay {
                if p < 1 && !reduceMotion {
                    DustField(seed: UInt64(truncatingIfNeeded: key)).opacity(Double(1 - p)).allowsHitTesting(false)
                }
            }
            .onAppear {
                guard p < 1 else { return }
                DustReveal.seen.insert(key)
                if reduceMotion { p = 1; return }
                withAnimation(.easeOut(duration: 0.75).delay(0.05)) { p = 1 }
            }
    }
}

/// «Пыль» на месте строк текста
struct DustField: View {
    let seed: UInt64
    var body: some View {
        Canvas { g, size in
            var rng = SplitMix(seed: seed)
            let line: CGFloat = 22
            var y: CGFloat = 6
            while y < size.height - 2 {
                // ширина «строки» — как у настоящего текста: последняя короче
                let last = y + line > size.height - 2
                let w = size.width * (last ? CGFloat(rng.next() % 50 + 30) / 100 : CGFloat(rng.next() % 15 + 85) / 100)
                for _ in 0..<Int(w / 2.2) {
                    let x = CGFloat(rng.next() % 10_000) / 10_000 * w
                    let dy = CGFloat(rng.next() % 100) / 100 * 12
                    let a = Double(rng.next() % 100) / 100 * 0.7
                    g.fill(Path(ellipseIn: CGRect(x: x, y: y + dy, width: 1.6, height: 1.6)), with: .color(.primary.opacity(a)))
                }
                y += line
            }
        }
    }
}

struct Chip: View {
    let text: String
    var selected = false

    var body: some View {
        Text(text)
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            .foregroundStyle(selected ? Color.black : Color.primary)
            .background(selected ? Color.lime : Color.primary.opacity(0.08), in: Capsule())
    }
}

struct NotRegisteredView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL

    var body: some View {
        VStack(spacing: 18) {
            Spacer()
            FlameMark(size: 70)
            Text("Почти готово")
                .font(.title.bold())
            Text("Завершите регистрацию в Telegram-боте Oxion: выберите роль, город и цель. Потом вернитесь сюда.")
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
            Spacer()
            if let bot = model.meta?.botUsername, !bot.isEmpty,
               let url = URL(string: "https://t.me/\(bot.replacingOccurrences(of: "@", with: ""))") {
                Button {
                    openURL(url)
                } label: {
                    Label("Открыть бота", systemImage: "paperplane.fill")
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(.glassProminent)
                .controlSize(.regular).lineLimit(1).minimumScaleFactor(0.75)
            }
            Button("Я зарегистрировался, проверить") {
                Task { await model.loadMe() }
            }
            .buttonStyle(.glass)
            .controlSize(.regular).lineLimit(1).minimumScaleFactor(0.75)
            Button("Выйти", role: .destructive) {
                Task { await model.logout() }
            }
            .padding(.top, 4)
        }
        .padding(24)
    }
}

// MARK: - Всплывающее сообщение в «стекле»

struct ToastModifier: ViewModifier {
    @Binding var text: String?

    func body(content: Content) -> some View {
        content.overlay(alignment: .top) {
            if let t = text {
                Text(t)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 12)
                    .glassEffect(.regular, in: .capsule)
                    .padding(.top, 8)
                    .padding(.horizontal, 24)
                    .transition(.move(edge: .top).combined(with: .opacity))
                    .task(id: t) {
                        try? await Task.sleep(for: .seconds(2.5))
                        withAnimation { text = nil }
                    }
            }
        }
        .animation(.spring(duration: 0.35), value: text)
    }
}

extension View {
    func toast(_ text: Binding<String?>) -> some View {
        modifier(ToastModifier(text: text))
    }
}

// MARK: - Шторка по размеру содержимого

/// Вешается на List / Form / ScrollView внутри шторки: шторка открывается ровно по высоте
/// содержимого (мало пунктов — низкая шторка, много — до ~90% экрана), а потянув вверх, её можно раскрыть целиком.
struct OxFitSheet: ViewModifier {
    var minHeight: CGFloat = 220
    @State private var h: CGFloat = 0
    @State private var detent: PresentationDetent = .medium

    private var maxHeight: CGFloat {
        (UIApplication.shared.connectedScenes.first as? UIWindowScene)?.screen.bounds.height ?? 800
    }

    private var detents: Set<PresentationDetent> {
        guard h > 0 else { return [.medium, .large] }
        return h >= maxHeight * 0.9 ? [.large] : [.height(h), .large]
    }

    func body(content: Content) -> some View {
        content
            .onScrollGeometryChange(for: CGFloat.self) { g in
                // высота пунктов + шапка с заголовком + полоска «домой» снизу
                g.contentSize.height + g.contentInsets.top + 28
            } action: { _, v in
                let nv = max(minHeight, v.rounded())
                // только растём: при поиске по списку шторка не «прыгает» вниз на каждую букву
                guard nv > h + 6 else { return }
                h = nv
                guard detent != .large else { return }     // пользователь сам раскрыл — не трогаем
                let d: PresentationDetent = nv >= maxHeight * 0.9 ? .large : .height(nv)
                withAnimation(.smooth(duration: 0.3)) { detent = d }
            }
            .presentationDetents(detents, selection: $detent)
            .presentationDragIndicator(.visible)
    }
}

extension View {
    /// Шторка по количеству содержимого (см. OxFitSheet)
    func oxFitSheet(min: CGFloat = 220) -> some View { modifier(OxFitSheet(minHeight: min)) }
}


/// Размер ОКНА приложения, а не экрана: на iPhone Duo (внутренний/внешний экран, сгиб, многозадачность)
/// и в многозадачности окно меньше экрана. Используйте вместо UIScreen.main.bounds.
enum OxScreen {
    /// можно звать откуда угодно: на главном потоке берём окно, иначе — разумный размер по умолчанию
    static var bounds: CGRect {
        if Thread.isMainThread { return MainActor.assumeIsolated { windowBounds() } }
        return CGRect(x: 0, y: 0, width: 390, height: 844)
    }
    @MainActor private static func windowBounds() -> CGRect {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        let scene = scenes.first { $0.activationState == .foregroundActive } ?? scenes.first
        return scene?.keyWindow?.bounds ?? scene?.windows.first?.bounds ?? UIScreen.main.bounds
    }
    static var size: CGSize { bounds.size }
    /// обычный iPhone в портрете (узкое высокое окно) — здесь работают эффекты «вокруг островка»
    static var isClassicPhone: Bool {
        let s = size
        return s.width <= 500 && s.height / max(1, s.width) > 1.9
    }
}
