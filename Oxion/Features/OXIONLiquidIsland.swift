import SwiftUI
import UIKit

// MARK: - Liquid Glass: аватарка «втекает» в Dynamic Island при прокрутке профиля
// Настоящий островок не трогаем: рисуем свою капсулу ровно под ним (чуть меньше — края прячутся
// за системной). Одна величина progress 0…1 от прокрутки управляет всем: местом и размером аватарки,
// перемычкой, преломлением, бликами и затемнением.

/// Все числа эффекта в одном месте
struct OXIONMorphConfiguration {
    /// аватарка в шапке профиля
    var avatarSize: CGFloat = 92
    /// с какого расстояния (от верха аватарки до низа островка) начинается слияние
    var travel: CGFloat = 150
    /// на сколько точек капсула меньше системного островка с каждой стороны
    var islandInset: CGFloat = 2.5
    /// максимальная ширина «перемычки» smooth-min
    var maxSmooth: CGFloat = 30

    /// Где островок на этом iPhone (в точках экрана). nil — островка нет (вырез или кнопка «Домой»).
    static func islandRect(safeTop: CGFloat, screenWidth: CGFloat) -> CGRect? {
        guard UIDevice.current.userInterfaceIdiom == .phone else { return nil }
        // iPhone Duo: внутренний экран широкий, островок/камеры в других местах — эффект не рисуем
        guard OxScreen.isClassicPhone else { return nil }
        // у моделей с островком верхний отступ 59–68 pt; у моделей с вырезом — 44–50
        guard safeTop >= 58 else { return nil }
        let width: CGFloat = 126, height: CGFloat = 37.33
        let top: CGFloat = safeTop >= 62 ? 14 : 11.33
        return CGRect(x: (screenWidth - width) / 2, y: top, width: width, height: height)
    }
}

/// Считает progress по положению аватарки в шапке (точно за пальцем, без таймеров)
@MainActor @Observable
final class OXIONProfileScrollController {
    var config = OXIONMorphConfiguration()
    /// где сейчас «место» аватарки в шапке (глобальные координаты)
    var slot: CGRect = .zero
    var island: CGRect?
    var screen: CGSize = .zero

    /// 0 — аватарка на месте, 1 — полностью ушла в островок
    /// прокрутка от верха (0 — в самом верху, меньше 0 — оттянули вниз)
    var scrollOffset: CGFloat = 0
    /// низ имени в шапке и низ верхней панели (глобально) — чтобы заголовок появлялся, только когда имя ушло под панель
    var nameBottom: CGFloat = .infinity
    var safeTop: CGFloat = 59
    var titleOpacity: Double {
        let bar = safeTop + 44
        return Double(min(1, max(0, (bar - nameBottom) / 18 + 1)))
    }

    /// Прогресс считаем от прокрутки, а не от расстояния до островка: в покое он строго 0,
    /// а 1 — когда верх аватарки дошёл до низа островка. Так шапка в покое всегда «целая».
    var progress: CGFloat {
        guard let island, slot.height > 0 else { return 0 }
        let restTop = slot.minY + scrollOffset
        let dist = max(40, restTop - island.maxY + slot.height * 0.35)
        return min(1, max(0, scrollOffset / dist))
    }

    /// в самом конце всё гаснет — системный островок закрывает своё место, ничего не выпирает
    var fade: CGFloat { 1 - smooth(max(0, (progress - 0.88) / 0.12)) }

    /// круг аватарки на этом шаге: центр и радиус
    func avatarCircle() -> (center: CGPoint, radius: CGFloat) {
        guard let island else { return (CGPoint(x: slot.midX, y: slot.midY), slot.width / 2) }
        let p = progress
        // фаза 1 (0…0.7): аватарка уменьшается и тянется к островку
        // фаза 2 (0.7…1): капля уходит внутрь капсулы и растворяется
        let p1 = smooth(min(1, p / 0.7))
        let p2 = smooth(max(0, (p - 0.7) / 0.3))
        let r0 = slot.width / 2
        // к касанию капля чуть больше половины высоты островка, потом быстро сжимается в ноль внутри него
        let rMid = island.height * 0.54
        let r = mix(r0, rMid, p1) * (1 - p2)
        // по Y — со шапкой, но заранее подтягивается: к p≈0.6 верх капли касается низа островка (появляется перемычка),
        // во второй фазе центр уходит в центр островка
        let follow = max(slot.midY, island.midY)
        let touch = island.maxY + r - 3
        let y1 = min(follow, mix(follow, touch, smooth(min(1, p / 0.6))))
        let y = mix(y1, island.midY, p2)
        return (CGPoint(x: island.midX, y: y), r)
    }

    /// гладкость перемычки: растёт, пока формы сближаются
    var smoothK: CGFloat { config.maxSmooth * smooth(min(1, max(0, progress - 0.2) / 0.45)) }
    /// фото «уходит» в стекло
    var darkness: CGFloat { smooth(max(0, (progress - 0.35) / 0.55)) }

    private func smooth(_ t: CGFloat) -> CGFloat { let x = min(1, max(0, t)); return x * x * (3 - 2 * x) }
    private func mix(_ a: CGFloat, _ b: CGFloat, _ t: CGFloat) -> CGFloat { a + (b - a) * t }
}

/// Обёртка над Metal-функцией oxLiquidMorph
enum OXIONLiquidMorphShader {
    static func shader(island: CGRect, inset: CGFloat, center: CGPoint, radius: CGFloat, k: CGFloat, progress: CGFloat, darkness: CGFloat) -> Shader {
        let i = island.insetBy(dx: inset, dy: inset)
        return ShaderLibrary.oxLiquidMorph(
            .float4(Float(i.midX), Float(i.midY), Float(i.width / 2), Float(i.height / 2)),
            .float3(Float(center.x), Float(center.y), Float(radius)),
            .float(Float(k)), .float(Float(progress)), .float(Float(darkness)))
    }
}

/// Аватарка со стеклянной оболочкой: объёмная кромка, отражение сверху, мягкая тень
struct OXIONAvatarGlass: View {
    let url: URL?
    let name: String
    var size: CGFloat
    var glass: Bool = true

    var body: some View {
        Avatar(url: url, name: name, size: size)
            .overlay {
                if glass {
                    ZStack {
                        // отражение: светлая дуга сверху
                        Circle()
                            .trim(from: 0.58, to: 0.92)
                            .stroke(LinearGradient(colors: [.white.opacity(0.75), .white.opacity(0)], startPoint: .top, endPoint: .bottom),
                                    style: StrokeStyle(lineWidth: max(1.5, size * 0.03), lineCap: .round))
                            .padding(size * 0.05)
                        // толщина стекла по кромке
                        Circle().strokeBorder(
                            AngularGradient(colors: [.white.opacity(0.55), .white.opacity(0.08), .black.opacity(0.25), .white.opacity(0.08), .white.opacity(0.55)], center: .center),
                            lineWidth: max(1, size * 0.022))
                        // объём: затемнение у края, свет в центре
                        Circle().fill(RadialGradient(colors: [.clear, .clear, .black.opacity(0.22)], center: .init(x: 0.42, y: 0.38),
                                                     startRadius: 0, endRadius: size * 0.62))
                    }
                    .allowsHitTesting(false)
                }
            }
            .shadow(color: .black.opacity(glass ? 0.28 : 0), radius: size * 0.12, y: size * 0.06)
    }
}

/// Капсула островка (для упрощённого режима «Уменьшение движения» и как подложка)
struct OXIONLiquidGlassIsland: View {
    let rect: CGRect
    var accent: CGFloat = 0

    var body: some View {
        Capsule()
            .fill(Color.black)
            .overlay(alignment: .bottom) {
                // фирменный индикатор: тонкая лаймовая линия света под островком
                Capsule()
                    .fill(Color(hex: 0xB2EE37).opacity(0.55 * accent))
                    .frame(width: rect.width * 0.38, height: 2)
                    .blur(radius: 1.5)
                    .offset(y: 3)
            }
            .frame(width: rect.width, height: rect.height)
            .position(x: rect.midX, y: rect.midY)
            .allowsHitTesting(false)
    }
}

/// Рисует обе формы одним шейдером (метаболы на SDF) поверх профиля
struct OXIONMetaballRenderer: View {
    let ctrl: OXIONProfileScrollController
    let url: URL?
    let name: String
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GeometryReader { g in
            // всё считаем в глобальных координатах экрана, рисуем — в своих
            let o = g.frame(in: .global).origin
            if let gIsland = ctrl.island, ctrl.slot.height > 0 {
                let island = gIsland.offsetBy(dx: -o.x, dy: -o.y)
                let slot = ctrl.slot.offsetBy(dx: -o.x, dy: -o.y)
                let p = ctrl.progress
                let ga = ctrl.avatarCircle()
                let a = (center: CGPoint(x: ga.center.x - o.x, y: ga.center.y - o.y), radius: ga.radius)
                if reduceMotion {
                    // без деформаций: аватарка просто едет со шапкой и плавно гаснет у островка
                    OXIONAvatarGlass(url: url, name: name, size: ctrl.slot.width)
                        .position(x: slot.midX, y: slot.midY)
                        .opacity(Double(1 - p))
                } else {
                    // слой: фото в круге — его шейдер преломляет и сливает с капсулой
                    Avatar(url: url, name: name, size: max(1, a.radius * 2))
                        .position(a.center)
                        .frame(width: g.size.width, height: g.size.height)
                        .layerEffect(OXIONLiquidMorphShader.shader(island: island, inset: ctrl.config.islandInset,
                                                                    center: a.center, radius: a.radius,
                                                                    k: ctrl.smoothK, progress: p, darkness: ctrl.darkness),
                                     maxSampleOffset: CGSize(width: 24, height: 24),
                                     isEnabled: p > 0.001)
                        .opacity(Double(ctrl.fade))
                        // пока не начали сливаться — аватарка со стеклянной оболочкой, как обычно
                        .overlay {
                            if p <= 0.001 {
                                OXIONAvatarGlass(url: url, name: name, size: ctrl.slot.width)
                                    .position(x: slot.midX, y: slot.midY)
                            }
                        }
                }
            }
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

extension View {
    /// Передать прокрутку списка/ленты в эффект
    func oxionMorphScroll(_ ctrl: OXIONProfileScrollController) -> some View {
        onScrollGeometryChange(for: CGFloat.self) { $0.contentOffset.y + $0.contentInsets.top } action: { _, v in
            ctrl.scrollOffset = v
        }
    }

    /// Подключить эффект к экрану: слой рисуется поверх всего, включая панель навигации
    func oxionIslandMorph(_ ctrl: OXIONProfileScrollController, url: URL?, name: String, enabled: Bool) -> some View {
        self
            .overlay { if enabled { OXIONMetaballRenderer(ctrl: ctrl, url: url, name: name) } }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { _ in
                guard let w = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first?.keyWindow else { return }
                ctrl.screen = w.bounds.size
                ctrl.safeTop = w.safeAreaInsets.top
                ctrl.island = OXIONMorphConfiguration.islandRect(safeTop: w.safeAreaInsets.top, screenWidth: w.bounds.width)
            }
    }
}

// MARK: - Общая шапка профиля (свой профиль и профиль собеседника выглядят одинаково)

/// Аватарка по центру (её рисует эффект островка), имя, подпись и строка «чипов».
/// На iPhone без островка аватарка рисуется прямо здесь.
struct OXProfileHero<Sub: View, Chips: View>: View {
    let morph: OXIONProfileScrollController
    let url: URL?
    let name: String
    var verified: Bool = false
    var badge: String? = nil
    /// кольцо историй: nil — историй нет, true — есть непросмотренные
    var ring: Bool? = nil
    var onAvatar: (() -> Void)? = nil
    @ViewBuilder var subtitle: () -> Sub
    @ViewBuilder var chips: () -> Chips

    var body: some View {
        VStack(spacing: 8) {
            Button { onAvatar?() } label: {
                Group {
                    if morph.island != nil {
                        Color.clear
                    } else {
                        OXIONAvatarGlass(url: url, name: name, size: morph.config.avatarSize)
                    }
                }
                .frame(width: morph.config.avatarSize, height: morph.config.avatarSize)
                .contentShape(Circle())
                .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: { morph.slot = $0 }
                .background {
                    if let ring {
                        StoryRing(unseen: ring, width: 2.6)
                            .padding(-6)
                            .opacity(Double(1 - min(1, morph.progress * 3)))
                    }
                }
                .overlay(alignment: .bottomTrailing) {
                    if let badge {
                        Image(systemName: badge)
                            .font(.system(size: 12, weight: .bold))
                            .foregroundStyle(Color.onLime)
                            .frame(width: 26, height: 26)
                            .background(Color.lime, in: Circle())
                            .overlay(Circle().stroke(Color.oxBg, lineWidth: 2.5))
                            .offset(x: 2, y: 2)
                            .opacity(Double(1 - min(1, morph.progress * 3)))
                    }
                }
            }
            .buttonStyle(.plain)
            .disabled(onAvatar == nil)
            .accessibilityLabel("Аватарка")

            HStack(spacing: 6) {
                Text(name).font(.system(size: 26, weight: .bold)).lineLimit(1).minimumScaleFactor(0.7)
                if verified { Image(systemName: "checkmark.seal.fill").font(.title3).foregroundStyle(Color.limeInk) }
            }
            .onGeometryChange(for: CGFloat.self) { $0.frame(in: .global).maxY } action: { morph.nameBottom = $0 }
            .padding(.top, 6)
            .padding(.horizontal, 24)
            subtitle()
                .font(.subheadline)
                .multilineTextAlignment(.center)
            HStack(spacing: 8) { chips() }
                .padding(.top, 2)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 0)
    }
}

extension View {
    /// без заголовка и без размытой полосы сверху — над шапкой только круглая кнопка «назад»
    func oxProfileChrome() -> some View {
        self
            .navigationTitle("")
            .navigationBarTitleDisplayMode(.inline)
            .scrollEdgeEffectHidden(true, for: .top)
    }
}
