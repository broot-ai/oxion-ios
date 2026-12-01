import WidgetKit
import SwiftUI

// MARK: - OXION FOOD: виджеты «Следующая доставка», «Мой рацион», «Подписка»
// Данные кладёт приложение (App Group) при каждом обновлении раздела FOOD; виджет обновляется по Timeline.

struct FoodEntry: TimelineEntry {
    let date: Date
    let snap: FoodWidgetSnap?
}

struct FoodProvider: TimelineProvider {
    func placeholder(in context: Context) -> FoodEntry { FoodEntry(date: Date(), snap: Self.sample) }
    func getSnapshot(in context: Context, completion: @escaping (FoodEntry) -> Void) {
        completion(FoodEntry(date: Date(), snap: FoodWidgetSnap.load() ?? (context.isPreview ? Self.sample : nil)))
    }
    func getTimeline(in context: Context, completion: @escaping (Timeline<FoodEntry>) -> Void) {
        let s = FoodWidgetSnap.load()
        // пока курьер едет — обновляемся чаще (iOS всё равно сама решает, когда именно)
        let onWay = ["picked", "on_way", "near"].contains(s?.nextStatus ?? "")
        let next = Date().addingTimeInterval(onWay ? 5 * 60 : 30 * 60)
        completion(Timeline(entries: [FoodEntry(date: Date(), snap: s)], policy: .after(next)))
    }
    static var sample: FoodWidgetSnap {
        var s = FoodWidgetSnap()
        s.hasSub = true; s.planTitle = "FIT"; s.daysLeft = 18; s.mealsLeft = 36; s.ends = "2026-12-31"
        s.kcal = 1240; s.kcalTarget = 2300; s.protein = 92; s.proteinTarget = 150; s.fat = 41; s.fatTarget = 70; s.carbs = 120; s.carbsTarget = 260
        s.nextStatus = "on_way"; s.nextStatusTitle = "Курьер в пути"; s.nextSlot = "12:00-14:00"; s.nextDish = "Курица с рисом"
        s.nextEta = Date().addingTimeInterval(14 * 60).timeIntervalSince1970
        return s
    }
}

private struct FoodBG: View {
    var body: some View {
        LinearGradient(colors: [Color(red: 0.07, green: 0.08, blue: 0.06), .black], startPoint: .top, endPoint: .bottom)
    }
}

// 1. Следующая доставка
struct FoodNextWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ox.food.next", provider: FoodProvider()) { e in
            FoodNextView(s: e.snap).containerBackground(for: .widget) { FoodBG() }
                .widgetURL(URL(string: e.snap?.nextId.map { "oxion://food/track/\($0)" } ?? "oxion://food"))
        }
        .configurationDisplayName("Следующая доставка")
        .description("Когда привезут еду и что сейчас с заказом.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryRectangular, .accessoryInline])
    }
}

struct FoodNextView: View {
    @Environment(\.widgetFamily) private var family
    let s: FoodWidgetSnap?
    private var onWay: Bool { ["picked", "on_way", "near"].contains(s?.nextStatus ?? "") }
    private var eta: Date? { s?.nextEta.map { Date(timeIntervalSince1970: $0) } }

    var body: some View {
        if let s, s.nextStatus != nil {
            switch family {
            case .accessoryInline:
                if onWay, let eta { Text("🛵 ") + Text(timerInterval: Date()...max(Date(), eta), countsDown: true) } else { Text("🍽 \(s.nextStatusTitle ?? "") · \(s.nextSlot ?? "")") }
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Label(s.nextStatusTitle ?? "", systemImage: onWay ? "scooter" : "fork.knife").font(.headline).widgetAccentable()
                    if onWay, let eta { Text(timerInterval: Date()...max(Date(), eta), countsDown: true).font(.caption.monospacedDigit()) }
                    else { Text(s.nextSlot ?? "").font(.caption) }
                    Text(s.nextDish ?? "").font(.caption2).lineLimit(1)
                }
            default:
                VStack(alignment: .leading, spacing: 6) {
                    Text("OXION FOOD").font(.system(size: 10, weight: .heavy)).tracking(1).foregroundStyle(Color.oxLime)
                    Text(s.nextStatusTitle ?? "").font(.system(size: 17, weight: .bold)).lineLimit(2).contentTransition(.numericText())
                    if family == .systemMedium { Text(s.nextDish ?? "").font(.caption).foregroundStyle(.secondary).lineLimit(2) }
                    Spacer(minLength: 0)
                    if onWay, let eta {
                        Text(timerInterval: Date()...max(Date(), eta), countsDown: true)
                            .font(.system(size: 28, weight: .bold, design: .rounded).monospacedDigit()).foregroundStyle(Color.oxLime)
                        Text("до прибытия").font(.caption2).foregroundStyle(.secondary)
                    } else {
                        Label(s.nextSlot ?? "", systemImage: "clock").font(.subheadline.bold())
                    }
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                Text("OXION FOOD").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.oxLime)
                Text(s?.hasSub == true ? "Доставок пока нет" : "Готовое питание по подписке").font(.subheadline.bold())
            }
            .foregroundStyle(.white)
        }
    }
}

// 2. Мой рацион
struct FoodRationWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ox.food.ration", provider: FoodProvider()) { e in
            FoodRationView(s: e.snap).containerBackground(for: .widget) { FoodBG() }
                .widgetURL(URL(string: "oxion://food/today"))
        }
        .configurationDisplayName("Мой рацион")
        .description("Калории и БЖУ за сегодня относительно цели.")
        .supportedFamilies([.systemSmall, .systemMedium, .accessoryCircular, .accessoryRectangular])
    }
}

struct FoodRationView: View {
    @Environment(\.widgetFamily) private var family
    let s: FoodWidgetSnap?
    private func p(_ v: Double, _ t: Double) -> Double { t > 0 ? min(1, v / t) : 0 }

    var body: some View {
        let s = s ?? FoodWidgetSnap()
        switch family {
        case .accessoryCircular:
            Gauge(value: p(s.kcal, s.kcalTarget)) { Text("ккал") } currentValueLabel: { Text("\(Int(s.kcal))").font(.caption2) }
                .gaugeStyle(.accessoryCircularCapacity)
        case .accessoryRectangular:
            VStack(alignment: .leading, spacing: 2) {
                Text("\(Int(s.kcal)) / \(Int(s.kcalTarget)) ккал").font(.headline).widgetAccentable()
                Text("Б \(Int(s.protein)) · Ж \(Int(s.fat)) · У \(Int(s.carbs))").font(.caption)
                ProgressView(value: p(s.kcal, s.kcalTarget))
            }
        case .systemMedium:
            HStack(spacing: 16) {
                ring(s.kcal, s.kcalTarget, Color.oxLime, 76, label: true)
                VStack(spacing: 8) {
                    bar("Белки", s.protein, s.proteinTarget, Color(red: 0.35, green: 0.78, blue: 0.98))
                    bar("Жиры", s.fat, s.fatTarget, Color(red: 1, green: 0.7, blue: 0.25))
                    bar("Углеводы", s.carbs, s.carbsTarget, Color(red: 0.75, green: 0.55, blue: 1))
                }
            }
            .foregroundStyle(.white)
        default:
            VStack(spacing: 6) {
                ring(s.kcal, s.kcalTarget, Color.oxLime, 78, label: true)
                Text("Б\(Int(s.protein)) Ж\(Int(s.fat)) У\(Int(s.carbs))").font(.caption2.bold()).foregroundStyle(.secondary)
            }
            .foregroundStyle(.white)
        }
    }

    private func ring(_ v: Double, _ t: Double, _ c: Color, _ size: CGFloat, label: Bool) -> some View {
        ZStack {
            Circle().stroke(c.opacity(0.2), lineWidth: 9)
            Circle().trim(from: 0, to: p(v, t)).stroke(c, style: StrokeStyle(lineWidth: 9, lineCap: .round)).rotationEffect(.degrees(-90))
            if label {
                VStack(spacing: 0) {
                    Text("\(Int(v))").font(.system(size: 18, weight: .bold, design: .rounded)).contentTransition(.numericText())
                    Text("из \(Int(t))").font(.system(size: 9)).foregroundStyle(.secondary)
                }
            }
        }
        .frame(width: size, height: size)
    }

    private func bar(_ t: String, _ v: Double, _ target: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            HStack { Text(t).font(.caption2.bold()); Spacer(); Text("\(Int(v))/\(Int(target))").font(.caption2.monospacedDigit()).foregroundStyle(.secondary) }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.opacity(0.2))
                    Capsule().fill(c).frame(width: g.size.width * p(v, target))
                }
            }
            .frame(height: 5)
        }
    }
}

// 3. Подписка
struct FoodSubWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ox.food.sub", provider: FoodProvider()) { e in
            FoodSubWidgetView(s: e.snap).containerBackground(for: .widget) { FoodBG() }
                .widgetURL(URL(string: "oxion://food/sub"))
        }
        .configurationDisplayName("Подписка FOOD")
        .description("Тариф, сколько дней и блюд осталось.")
        .supportedFamilies([.systemSmall, .accessoryRectangular, .accessoryInline])
    }
}

struct FoodSubWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let s: FoodWidgetSnap?
    var body: some View {
        let s = s ?? FoodWidgetSnap()
        if !s.hasSub {
            VStack(alignment: .leading, spacing: 4) {
                Text("OXION FOOD").font(.system(size: 10, weight: .heavy)).foregroundStyle(Color.oxLime)
                Text("Подписки нет").font(.subheadline.bold())
            }
            .foregroundStyle(.white)
        } else {
            switch family {
            case .accessoryInline:
                Text("\(s.planTitle ?? "") · \(s.daysLeft) дн · \(s.mealsLeft) блюд")
            case .accessoryRectangular:
                VStack(alignment: .leading, spacing: 1) {
                    Text("OXION FOOD \(s.planTitle ?? "")").font(.headline).widgetAccentable()
                    Text("\(s.daysLeft) дней · \(s.mealsLeft) блюд").font(.caption)
                    Text("до \(s.ends ?? "")").font(.caption2)
                }
            default:
                VStack(alignment: .leading, spacing: 4) {
                    Text("OXION FOOD").font(.system(size: 10, weight: .heavy)).tracking(1).foregroundStyle(Color.oxLime)
                    Text(s.planTitle ?? "").font(.system(size: 30, weight: .black))
                    Spacer(minLength: 0)
                    HStack(alignment: .firstTextBaseline, spacing: 3) {
                        Text("\(s.daysLeft)").font(.system(size: 22, weight: .bold, design: .rounded)).contentTransition(.numericText())
                        Text("дней").font(.caption).foregroundStyle(.secondary)
                    }
                    Text("\(s.mealsLeft) блюд · до \(s.ends ?? "")").font(.caption2).foregroundStyle(.secondary)
                }
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}
