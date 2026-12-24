import SwiftUI
import WebKit

/// Живые 3D-объекты из артефактов: лаймовый алмаз и стеклянное пламя (WebGL).
/// Как в Telegram-кошельке: маленький на месте; нажали — вырастает, его можно крутить; отпустили — возвращается.
enum GlassKind: String { case gem, flame }

struct GlassObjectView: View {
    let kind: GlassKind
    var size: CGFloat
    /// во сколько раз вырастает под пальцем
    var grow: CGFloat = 3.2
    @State private var pressed = false

    var body: some View {
        let big = size * grow
        GlassWeb(kind: kind) { p in
            guard p != pressed else { return }
            Haptic.tap(p ? .medium : .soft)
            withAnimation(.spring(duration: 0.45, bounce: 0.32)) { pressed = p }
        }
        // рисуем крупно (чётко при увеличении), в покое уменьшаем
        .frame(width: big, height: big)
        .scaleEffect(pressed ? 1 : 1 / grow)
        .frame(width: size, height: size)
        .zIndex(pressed ? 100 : 0)
        .accessibilityLabel(kind == .gem ? "Алмаз — можно покрутить" : "Пламя — можно покрутить")
    }
}

private struct GlassWeb: UIViewRepresentable {
    let kind: GlassKind
    var onPress: (Bool) -> Void

    @MainActor final class Coord: NSObject, WKScriptMessageHandler {
        var onPress: (Bool) -> Void
        init(_ f: @escaping (Bool) -> Void) { onPress = f }
        func userContentController(_ c: WKUserContentController, didReceive m: WKScriptMessage) {
            onPress((m.body as? String) == "down")
        }
    }

    func makeCoordinator() -> Coord { Coord(onPress) }

    func makeUIView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.userContentController.add(context.coordinator, name: "ox")
        cfg.allowsInlineMediaPlayback = true
        let wv = WKWebView(frame: .zero, configuration: cfg)
        wv.isOpaque = false
        wv.backgroundColor = .clear
        wv.scrollView.backgroundColor = .clear
        wv.scrollView.isScrollEnabled = false
        wv.scrollView.bounces = false
        wv.scrollView.contentInsetAdjustmentBehavior = .never
        wv.allowsLinkPreview = false
        if let url = Bundle.main.url(forResource: kind.rawValue, withExtension: "html") {
            wv.loadFileURL(url, allowingReadAccessTo: url.deletingLastPathComponent())
        }
        return wv
    }

    func updateUIView(_ v: WKWebView, context: Context) { context.coordinator.onPress = onPress }

    static func dismantleUIView(_ v: WKWebView, coordinator: Coord) {
        v.configuration.userContentController.removeScriptMessageHandler(forName: "ox")
    }
}
