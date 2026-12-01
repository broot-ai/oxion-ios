import ActivityKit
import WidgetKit
import SwiftUI

// MARK: - OXION FOOD: доставка в Dynamic Island и на экране блокировки
// Три состояния: готовим → в пути → рядом, затем «Доставлено». Время — системный обратный отсчёт (обновляется без пушей).

struct FoodLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: OxionFoodAttributes.self) { ctx in
            FoodLockView(s: ctx.state, num: ctx.attributes.num)
                .padding(18)
                .activityBackgroundTint(Color.black.opacity(0.9))
                .activitySystemActionForegroundColor(Color.oxLime)
                .widgetURL(URL(string: "oxion://food/track/\(ctx.attributes.orderId)"))
        } dynamicIsland: { ctx in
            let s = ctx.state
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    FoodEmoji(step: s.step, size: 44).padding(.leading, 4)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(headline(s)).font(.headline).lineLimit(1)
                        Text(sub(s)).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    FoodEta(s: s, big: false).padding(.trailing, 4)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    VStack(spacing: 8) {
                        FoodTrackLine(s: s)
                        if s.step == 2 {
                            Text("Ваш заказ почти у двери — встречайте курьера").font(.caption).foregroundStyle(Color.oxLime)
                        }
                        Link(destination: URL(string: "oxion://food/track/\(ctx.attributes.orderId)")!) {
                            Text(s.step >= 1 ? "Открыть карту" : "Открыть отслеживание")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(.black)
                                .frame(maxWidth: .infinity).frame(height: 36)
                                .background(Color.oxLime, in: Capsule())
                        }
                    }
                    .padding(.horizontal, 6)
                }
            } compactLeading: {
                HStack(spacing: 3) {
                    Image("ox-logo-w").resizable().scaledToFit().frame(width: 10, height: 13)
                    Image(systemName: s.step == 0 ? "frying.pan.fill" : s.step == 1 ? "scooter" : s.step == 2 ? "location.fill" : "checkmark")
                        .font(.caption2).foregroundStyle(Color.oxLime)
                        .symbolEffect(.pulse, isActive: s.step == 2)
                }
                .padding(.leading, 2)
            } compactTrailing: {
                if s.step >= 3 {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.oxLime)
                } else if s.step == 2 {
                    Text("Рядом").font(.caption2.bold()).foregroundStyle(Color.oxLime)
                } else {
                    Text(timerInterval: Date()...max(Date(), s.eta), countsDown: true, showsHours: false)
                        .font(.caption2.monospacedDigit().bold()).foregroundStyle(Color.oxLime)
                        .frame(maxWidth: 44)
                }
            } minimal: {
                Image(systemName: s.step == 0 ? "frying.pan.fill" : s.step == 1 ? "scooter" : s.step == 2 ? "location.fill" : "checkmark")
                    .foregroundStyle(Color.oxLime)
            }
            .keylineTint(Color.oxLime)
            .widgetURL(URL(string: "oxion://food/track/\(ctx.attributes.orderId)"))
        }
    }

    private func headline(_ s: OxionFoodAttributes.ContentState) -> String {
        switch s.step {
        case 0: "Готовим ваш заказ"
        case 1: "Курьер в пути"
        case 2: "Курьер рядом"
        default: s.status == "cancelled" ? "Заказ отменён" : "Заказ доставлен"
        }
    }
    private func sub(_ s: OxionFoodAttributes.ContentState) -> String {
        switch s.step {
        case 0: s.kitchen + " · " + s.title
        case 1: [s.courier, s.km.map { String(format: "%.1f км", $0) }].compactMap { $0 }.joined(separator: " · ")
        case 2: "Подготовьтесь встретить"
        default: "Приятного аппетита!"
        }
    }
}

struct FoodLockView: View {
    let s: OxionFoodAttributes.ContentState
    let num: String
    var body: some View {
        VStack(spacing: 14) {
            HStack(alignment: .center, spacing: 14) {
                FoodEmoji(step: s.step, size: 58)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.system(size: 20, weight: .semibold)).foregroundStyle(.white).lineLimit(1)
                    Text(subtitle).font(.subheadline).foregroundStyle(.white.opacity(0.6)).lineLimit(1)
                }
                Spacer(minLength: 4)
                FoodEta(s: s, big: true)
            }
            if s.step < 3 { FoodTrackLine(s: s) }
        }
    }
    private var title: String {
        switch s.step { case 0: "Готовим вашу еду"; case 1: "Курьер в пути"; case 2: "Уже рядом"; default: s.status == "cancelled" ? "Заказ отменён" : "Заказ доставлен" }
    }
    private var subtitle: String {
        switch s.step {
        case 0: s.dish
        case 1: (s.courier.map { $0 + " везёт заказ" } ?? "Везём заказ") + (s.km.map { String(format: " · %.1f км", $0) } ?? "")
        case 2: "Ваш заказ почти у двери"
        default: "Отметьте блюда съеденными в OXION"
        }
    }
}

/// Эмодзи этапа: повар → самокат → булавка → готово
struct FoodEmoji: View {
    let step: Int
    let size: CGFloat
    var body: some View {
        Text(step == 0 ? "👨‍🍳" : step == 1 ? "🛵" : step == 2 ? "📍" : "✅")
            .font(.system(size: size * 0.72))
            .frame(width: size, height: size)
            .contentTransition(.opacity)
    }
}

struct FoodEta: View {
    let s: OxionFoodAttributes.ContentState
    let big: Bool
    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            if s.step >= 3 {
                Image(systemName: "checkmark.circle.fill").font(.system(size: big ? 34 : 24)).foregroundStyle(Color.oxLime)
            } else {
                Text(timerInterval: Date()...max(Date(), s.eta), countsDown: true, showsHours: false)
                    .font(.system(size: big ? 34 : 22, weight: .bold, design: .rounded).monospacedDigit())
                    .foregroundStyle(Color.oxLime)
                    .multilineTextAlignment(.trailing)
                    .frame(width: big ? 104 : 70, alignment: .trailing)
                Text(s.step == 0 ? "до доставки" : "мин осталось").font(.caption).foregroundStyle(.white.opacity(0.8))
            }
        }
    }
}

/// Линия «кухня — курьер — дом» с заполнением по прогрессу
struct FoodTrackLine: View {
    let s: OxionFoodAttributes.ContentState
    var body: some View {
        let p = s.step == 0 ? 0.18 : s.step == 1 ? 0.55 : s.step == 2 ? 0.88 : 1
        VStack(spacing: 4) {
            GeometryReader { g in
                let w = g.size.width
                ZStack(alignment: .leading) {
                    Path { path in path.move(to: CGPoint(x: 6, y: 18)); path.addLine(to: CGPoint(x: w - 6, y: 18)) }
                        .stroke(Color.white.opacity(0.7), style: StrokeStyle(lineWidth: 3, lineCap: .round, dash: [8, 7]))
                    Capsule().fill(Color.oxLime).frame(width: max(6, (w - 12) * p), height: 4).position(x: 6 + max(6, (w - 12) * p) / 2, y: 18)
                    Circle().fill(Color.oxLime).frame(width: 12, height: 12).overlay(Circle().stroke(.white, lineWidth: 2)).position(x: 6, y: 18)
                    Circle().fill(.white).frame(width: 10, height: 10).position(x: w / 2, y: 18)
                    Circle().fill(s.step >= 3 ? Color.oxLime : .white).frame(width: 10, height: 10).position(x: w - 6, y: 18)
                    Text("🛵").font(.system(size: 18)).position(x: 6 + (w - 12) * p, y: 2)
                    Text("🏠").font(.system(size: 16)).position(x: w - 8, y: 0)
                }
            }
            .frame(height: 26)
            HStack {
                VStack(alignment: .leading, spacing: 0) {
                    Text(s.kitchen).font(.caption.weight(.semibold)).foregroundStyle(.white).lineLimit(1)
                    Text("Кухня").font(.caption2).foregroundStyle(.white.opacity(0.6))
                }
                Spacer()
                Text("Дом").font(.caption.weight(.semibold)).foregroundStyle(.white)
            }
        }
    }
}
