import SwiftUI

// Компактная лента как в Telegram «Новости»: 3 строки текста и превью справа.
// Переключение — кнопкой вверху или щипком двумя пальцами (развести — подробно, свести — компактно).

enum FeedDensity {
    static var compact: Bool {
        get { UserDefaults.standard.bool(forKey: "feed.compact") }
        set { UserDefaults.standard.set(newValue, forKey: "feed.compact") }
    }
    /// подсказку «можно развернуть двумя пальцами» прячем, как только человек сам сделал щипок
    static var hintDone: Bool {
        get { UserDefaults.standard.bool(forKey: "feed.pinchHintDone") }
        set { UserDefaults.standard.set(newValue, forKey: "feed.pinchHintDone") }
    }
}

/// строка компактной ленты
struct CompactPostRow: View {
    let post: Post
    var repostBy: String?
    var onOpen: () -> Void
    var onUser: (Int) -> Void

    var body: some View {
        Button(action: onOpen) {
            HStack(alignment: .top, spacing: 10) {
                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Button { onUser(post.author.id) } label: {
                            HStack(spacing: 6) {
                                Avatar(url: API.media(post.author.photo), name: post.author.name ?? "?", size: 20)
                                Text(post.author.name ?? "").font(.subheadline.weight(.semibold)).lineLimit(1)
                            }
                        }
                        .buttonStyle(.plain)
                        if let at = post.at {
                            Text(FeedTime.ago(at)).font(.caption).foregroundStyle(.secondary)
                        }
                        if let r = repostBy {
                            Label(r, systemImage: "arrow.2.squarepath").font(.caption2).foregroundStyle(.secondary).lineLimit(1)
                        }
                    }
                    Text(preview)
                        .font(.subheadline)
                        .foregroundStyle(.primary.opacity(0.85))
                        .lineLimit(3)
                        .multilineTextAlignment(.leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                if let ph = post.photos?.first, let u = API.media(ph) {
                    OxRemoteImage(url: u) { Color.primary.opacity(0.06) }
                        .frame(width: 62, height: 62)
                        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var preview: String {
        let t = (post.text ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if !t.isEmpty { return t }
        if post.workout != nil { return "🏋️ Тренировка" }
        if post.poll != nil { return "📊 Опрос" }
        if (post.photos?.count ?? 0) > 0 { return "📷 Фото" }
        return "Публикация"
    }
}

/// подсказка с живой картинкой: два пальца разводятся — карточка растёт
struct PinchHintCard: View {
    var onClose: () -> Void
    var body: some View {
        VStack(spacing: 10) {
            TimelineView(.animation) { tl in
                let t = tl.date.timeIntervalSinceReferenceDate.truncatingRemainder(dividingBy: 2.4) / 2.4
                // 0…0.5 — разводим, 0.5…1 — сводим
                let k = CGFloat(t < 0.5 ? t * 2 : (1 - t) * 2)
                let e = k * k * (3 - 2 * k)
                ZStack {
                    RoundedRectangle(cornerRadius: 10, style: .continuous)
                        .fill(Color.limeInk.opacity(0.12))
                        .frame(width: 120, height: 54 + 24 * e)
                    VStack(alignment: .leading, spacing: 5) {
                        Capsule().fill(Color.limeInk.opacity(0.35)).frame(width: 70, height: 6)
                        Capsule().fill(Color.limeInk.opacity(0.22)).frame(width: 90, height: 5)
                        Capsule().fill(Color.limeInk.opacity(0.22)).frame(width: 60 + 30 * e, height: 5)
                            .opacity(0.4 + 0.6 * e)
                    }
                    .frame(width: 104, alignment: .leading)
                    Circle().fill(Color.limeInk).frame(width: 14, height: 14)
                        .offset(x: 10 - 22 * e, y: 6 - 16 * e)
                    Circle().fill(Color.limeInk).frame(width: 14, height: 14)
                        .offset(x: 24 + 22 * e, y: 14 + 16 * e)
                }
                .frame(height: 84)
            }
            Text("Ленту можно развернуть двумя пальцами")
                .font(.subheadline.weight(.semibold))
            Text("Разведите — посты целиком, сведите — компактный список")
                .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 14)
        .background(Color.limeInk.opacity(0.06), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(alignment: .topTrailing) {
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary).padding(10) }
                .buttonStyle(.plain)
                .accessibilityLabel("Скрыть подсказку")
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}

/// щипок двумя пальцами на уровне UIKit: срабатывает вместе с прокруткой (SwiftUI-жест прокрутка «съедала»)
struct FeedPinchGesture: UIGestureRecognizerRepresentable {
    var onPinch: (_ expand: Bool) -> Void

    func makeUIGestureRecognizer(context: Context) -> UIPinchGestureRecognizer {
        let g = UIPinchGestureRecognizer()
        g.cancelsTouchesInView = false
        g.delegate = context.coordinator
        return g
    }

    func makeCoordinator(converter: CoordinateSpaceConverter) -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, UIGestureRecognizerDelegate {
        var fired = false
        func gestureRecognizer(_ g: UIGestureRecognizer, shouldRecognizeSimultaneouslyWith other: UIGestureRecognizer) -> Bool { true }
    }

    func handleUIGestureRecognizerAction(_ g: UIPinchGestureRecognizer, context: Context) {
        let c = context.coordinator
        switch g.state {
        case .began: c.fired = false
        case .changed:
            // срабатываем прямо во время щипка, один раз
            guard !c.fired else { return }
            if g.scale > 1.15 { c.fired = true; onPinch(true) }
            else if g.scale < 0.87 { c.fired = true; onPinch(false) }
        default: c.fired = false
        }
    }
}
