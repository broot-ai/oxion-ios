import SwiftUI
import UIKit

// MARK: - Шторка «Устройства» как Пункт управления iOS: свайп вниз от Dynamic Island
// Отдельное окно над приложением (и над открытыми листами). Пока шторка закрыта,
// окно ловит касания только в узкой зоне вокруг острова, всё остальное проходит в приложение.
// Первый свайп сверху iOS отдаёт приложению (defersSystemGestures), поэтому «Центр уведомлений»
// внутри OXION открывается вторым свайпом — так же, как в играх.

@MainActor
@Observable
final class PullPanel {
    static let shared = PullPanel()

    /// 0 — закрыта, 1 — открыта полностью
    var progress: CGFloat = 0
    private(set) var isOpen = false
    private var crossed = false
    fileprivate var window: PullPanelWindow?
    fileprivate weak var model: AppModel?

    /// ширина зоны захвата вокруг острова
    var active: Bool { isOpen || progress > 0.001 }

    func attach(_ model: AppModel) {
        self.model = model
        guard window == nil,
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first else { return }
        let w = PullPanelWindow(windowScene: scene)
        // выше листов и строки состояния, ниже окна сообщений
        w.windowLevel = UIWindow.Level(rawValue: UIWindow.Level.statusBar.rawValue + 2)
        w.backgroundColor = .clear
        let host = PullPanelHost(rootView: AnyView(PullPanelRoot().environment(model).modifier(OxThemeModifier())))
        host.view.backgroundColor = .clear
        w.rootViewController = host
        w.overrideUserInterfaceStyle = OxTheme.current.uiStyle
        w.isHidden = false
        window = w
        host.setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
        installPan(scene)
    }

    // MARK: свайп от острова ловим прямо в основном окне — касания и прокрутка не блокируются

    private var pan: UIPanGestureRecognizer?
    private let panDelegate = PullPanDelegate()
    fileprivate var panStartProgress: CGFloat = 0
    /// где сейчас остров (для анимации «вытекания» шторки)
    var islandRect: CGRect = CGRect(x: 0, y: 11, width: 126, height: 37)

    private func installPan(_ scene: UIWindowScene) {
        guard pan == nil,
              let main = scene.windows.first(where: { $0.windowLevel == .normal && !($0 is PullPanelWindow) }) else { return }
        let g = UIPanGestureRecognizer(target: panDelegate, action: #selector(PullPanDelegate.handle(_:)))
        g.delegate = panDelegate
        g.maximumNumberOfTouches = 1
        main.addGestureRecognizer(g)
        pan = g
        updateIsland(scene, width: main.bounds.width)
    }

    func updateIsland(_ scene: UIWindowScene, width: CGFloat) {
        if let r = IslandGeometry.rect(in: scene)?.frame {
            islandRect = r.insetBy(dx: -4, dy: -3)
        } else {
            islandRect = CGRect(x: (width - 126) / 2, y: 11, width: 126, height: 37)
        }
    }

    /// Зона старта: сам остров и полоса прямо под ним
    static func zone(in w: UIView) -> CGRect {
        let top = max(44, w.safeAreaInsets.top)
        let width: CGFloat = 220
        return CGRect(x: (w.bounds.width - width) / 2, y: 0, width: width, height: top + 46)
    }

    func show() {
        if window == nil, let model { attach(model) }
        OxHaptics.play(.select)
        withAnimation(.spring(duration: 0.5, bounce: 0.22)) { progress = 1; isOpen = true }
    }

    func hide() {
        withAnimation(.spring(duration: 0.42, bounce: 0.08)) { progress = 0; isOpen = false }
        crossed = false
        // клавиатура и нажатия — снова основному окну
        UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
            .flatMap { $0.windows }.first { $0.windowLevel == .normal }?.makeKey()
    }

    /// Ведём шторку пальцем. from — с какого прогресса начали тянуть.
    func drag(_ dy: CGFloat, from: CGFloat, height: CGFloat) {
        let raw = from + dy / max(300, height * 0.55)
        // за пределами 0…1 — «резинка»
        let p = raw > 1 ? 1 + (raw - 1) * 0.15 : max(0, raw)
        progress = p
        if p >= 0.45 && !crossed { crossed = true; Haptic.tap(.light) }
        else if p < 0.35 { crossed = false }
    }

    func end(predicted: CGFloat, from: CGFloat, height: CGFloat) {
        let target = from + predicted / max(300, height * 0.55)
        if target > 0.5 { show() } else { hide() }
    }
}

/// Окно шторки: закрытая — пропускает все касания в приложение
final class PullPanelWindow: UIWindow {
    override func hitTest(_ point: CGPoint, with event: UIEvent?) -> UIView? {
        PullPanel.shared.active ? super.hitTest(point, with: event) : nil
    }
}

/// Распознаёт протяжку вниз, начатую на острове или прямо под ним
@MainActor
final class PullPanDelegate: NSObject, UIGestureRecognizerDelegate {
    @objc func handle(_ g: UIPanGestureRecognizer) {
        guard let v = g.view else { return }
        let p = PullPanel.shared
        let h = v.bounds.height
        let dy = g.translation(in: v).y
        switch g.state {
        case .began:
            p.panStartProgress = 0
            OxHaptics.play(.select)
            p.drag(dy, from: 0, height: h)
        case .changed:
            p.drag(dy, from: 0, height: h)
        case .ended:
            p.end(predicted: dy + g.velocity(in: v).y * 0.25, from: 0, height: h)
        case .cancelled, .failed:
            p.hide()
        default: break
        }
    }

    func gestureRecognizerShouldBegin(_ g: UIGestureRecognizer) -> Bool {
        guard let pan = g as? UIPanGestureRecognizer, let v = pan.view else { return false }
        let open = PullPanel.shared.active
        if open { return false }
        let vel = pan.velocity(in: v)
        guard vel.y > 0, vel.y > abs(vel.x) * 1.2 else { return false }
        // точка, где палец коснулся экрана
        let now = pan.location(in: v), t = pan.translation(in: v)
        let start = CGPoint(x: now.x - t.x, y: now.y - t.y)
        return PullPanel.zone(in: v).contains(start)
    }

    /// Прокрутка под островом ждёт, пока мы решим, наш ли это свайп (решаем за первые пиксели)
    func gestureRecognizer(_ g: UIGestureRecognizer, shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        other.view is UIScrollView
    }

    func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { false }
}

/// Просим iOS отдавать первый свайп сверху приложению
final class PullPanelHost: UIHostingController<AnyView> {
    override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge { .top }
    override var prefersStatusBarHidden: Bool { false }
}

struct PullPanelRoot: View {
    @State private var panel = PullPanel.shared
    @State private var startFrom: CGFloat?

    var body: some View {
        GeometryReader { g in
            let h = g.size.height + g.safeAreaInsets.top + g.safeAreaInsets.bottom
            let p = min(1, panel.progress)
            ZStack(alignment: .top) {
                if panel.active {
                    // размытый фон, как у Пункта управления
                    ZStack {
                        Rectangle().fill(.ultraThinMaterial)
                        Color.black.opacity(0.18)
                    }
                    .ignoresSafeArea()
                    .opacity(p)
                    .onTapGesture { panel.hide() }

                    DevicePanelView(overlay: true) { panel.hide() }
                        .scaleEffect(0.35 + 0.65 * ease(p), anchor: .top)
                        .offset(y: -(1 - p) * 30 + max(0, panel.progress - 1) * 300)
                        .opacity(Double(max(0, min(1, (p - 0.15) * 1.6))))
                        .blur(radius: (1 - p) * 10)
                        .allowsHitTesting(panel.isOpen)

                    // свайп вверх снизу (как полоска «домой») закрывает шторку
                    VStack(spacing: 0) {
                        Spacer()
                        Capsule().fill(.primary.opacity(0.35)).frame(width: 46, height: 5).padding(.bottom, 10)
                            .opacity(p)
                    }
                    .frame(height: 90)
                    .frame(maxWidth: .infinity)
                    .contentShape(Rectangle())
                    .frame(maxHeight: .infinity, alignment: .bottom)
                    .ignoresSafeArea()
                    .gesture(closeDrag(h))
                }

                // «капля» из Dynamic Island: остров растягивается вниз и растворяется в шторке
                if panel.active && p < 0.98 {
                    islandBlob(p: p, width: g.size.width)
                        .ignoresSafeArea()
                        .allowsHitTesting(false)
                }
            }
        }
        .defersSystemGestures(on: .top)
    }

    private func ease(_ x: CGFloat) -> CGFloat { 1 - pow(1 - min(1, max(0, x)), 3) }

    /// Чёрная форма острова: при протяжке растёт вниз и вширь, скругления увеличиваются, потом тает
    private func islandBlob(p: CGFloat, width: CGFloat) -> some View {
        let r = panel.islandRect
        let k = ease(min(1, p / 0.55))
        let w = r.width + (width - 24 - r.width) * k
        let hh = r.height + (230 - r.height) * k
        let radius = r.height / 2 + (44 - r.height / 2) * k
        let fade = p < 0.3 ? 1 : max(0, 1 - (p - 0.3) / 0.35)
        return RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(.black)
            .frame(width: w, height: hh)
            .position(x: width / 2, y: r.minY + hh / 2)
            .opacity(fade)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    private func closeDrag(_ h: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 4, coordinateSpace: .global)
            .onChanged { v in
                if startFrom == nil { startFrom = panel.progress }
                panel.drag(min(0, v.translation.height), from: startFrom ?? 1, height: h)
            }
            .onEnded { v in
                if abs(v.translation.height) < 6 { panel.hide() }
                else { panel.end(predicted: min(0, v.predictedEndTranslation.height), from: startFrom ?? 1, height: h) }
                startFrom = nil
            }
    }
}
