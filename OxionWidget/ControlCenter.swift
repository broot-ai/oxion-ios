import WidgetKit
import SwiftUI
import AppIntents

// Пункт управления iOS 18+: кнопки OXION. Каждая открывает нужный раздел приложения,
// даже если оно было закрыто (OpenOxionIntent выполняется при запуске OXION).

struct StartWorkoutControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.start") {
            ControlWidgetButton(action: OpenOxionIntent(route: "workout")) {
                Label("Тренировка", systemImage: "figure.strengthtraining.traditional")
            }
        }
        .displayName("Начать тренировку")
        .description("Открыть текущую или сегодняшнюю тренировку")
    }
}

struct RestTimerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.rest") {
            ControlWidgetButton(action: OpenOxionIntent(route: "workout")) {
                Label("Отдых", systemImage: "timer")
            }
        }
        .displayName("Таймер отдыха")
        .description("Перейти к активной тренировке и таймеру отдыха")
    }
}

struct FavoritesControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.favorites") {
            ControlWidgetButton(action: OpenOxionIntent(route: "favorites")) {
                Label("Избранные", systemImage: "heart.fill")
            }
        }
        .displayName("Избранные тренеры")
        .description("Открыть избранных тренеров OXION")
    }
}

struct ActivityControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.activity") {
            ControlWidgetButton(action: OpenOxionIntent(route: "diary")) {
                Label("Активность", systemImage: "chart.bar.fill")
            }
        }
        .displayName("Моя активность")
        .description("Дневник и статистика недели")
    }
}

// MARK: - NFC и сканер

/// Сразу открывает окно NFC: приложить iPhone к метке — вход или выход из зала
struct NFCControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.nfc") {
            ControlWidgetButton(action: OpenOxionIntent(route: "nfc")) {
                Label("NFC", systemImage: "wave.3.right")
            }
        }
        .displayName("NFC: вход в зал")
        .description("Сразу открыть считыватель NFC для отметки входа и выхода")
    }
}

/// Сразу открывает камеру-сканер QR-кодов OXION
struct ScannerControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: "ru.oxion.app.control.scan") {
            ControlWidgetButton(action: OpenOxionIntent(route: "scan")) {
                Label("Сканер", systemImage: "qrcode.viewfinder")
            }
        }
        .displayName("Сканер QR OXION")
        .description("Сразу открыть камеру для QR-кодов: профили, клубы, пропуска")
    }
}

// MARK: - Маленький виджет «Вход в зал»

struct NFCEntryProvider: TimelineProvider {
    struct Entry: TimelineEntry { let date: Date }
    func placeholder(in context: Context) -> Entry { Entry(date: .now) }
    func getSnapshot(in context: Context, completion: @escaping (Entry) -> Void) { completion(Entry(date: .now)) }
    func getTimeline(in context: Context, completion: @escaping (Timeline<Entry>) -> Void) {
        completion(Timeline(entries: [Entry(date: .now)], policy: .never))
    }
}

struct NFCEntryWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "ox.nfc.entry", provider: NFCEntryProvider()) { _ in
            NFCEntryView()
                .containerBackground(for: .widget) { WidgetBG() }
                .widgetURL(URL(string: "oxion://nfc"))
        }
        .configurationDisplayName("Вход в зал по NFC")
        .description("Нажмите — сразу откроется считыватель NFC. Приложите iPhone к метке зала.")
        .supportedFamilies([.systemSmall, .accessoryCircular, .accessoryRectangular])
    }
}

struct NFCEntryView: View {
    @Environment(\.widgetFamily) private var family
    private let lime = Color.oxLime

    var body: some View {
        switch family {
        case .accessoryCircular:
            ZStack {
                AccessoryWidgetBackground()
                Image(systemName: "wave.3.right").font(.title2.weight(.semibold)).widgetAccentable()
            }
            .accessibilityLabel("NFC: вход в зал")
        case .accessoryRectangular:
            HStack(spacing: 8) {
                Image(systemName: "wave.3.right").font(.title2.weight(.semibold)).widgetAccentable()
                VStack(alignment: .leading, spacing: 1) {
                    Text("Вход в зал").font(.headline)
                    Text("NFC · приложите iPhone").font(.caption)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 0) {
                ZStack {
                    Circle().fill(lime).frame(width: 52, height: 52)
                    Image(systemName: "wave.3.right").font(.system(size: 24, weight: .bold)).foregroundStyle(.black)
                }
                Spacer(minLength: 6)
                Text("Вход в зал").font(.system(size: 17, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                Text("Нажмите и приложите iPhone к метке").font(.caption2.weight(.semibold)).foregroundStyle(.white.opacity(0.65))
                    .lineLimit(2)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        }
    }
}
