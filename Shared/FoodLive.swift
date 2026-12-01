import Foundation
import ActivityKit
#if !WIDGET_EXT
import WidgetKit
#endif

// MARK: - OXION FOOD: Live Activity доставки (общие данные приложения и расширения)
// Состояние приходит с сервера (APNs liveactivity) в том же виде — даты как секунды с 1970, чтобы не зависеть от кодировки Date.

struct OxionFoodAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        /// placed, accepted, cooking, packing, ready, picked, on_way, near, delivered, cancelled
        var status: String
        var title: String
        /// 0 — готовим, 1 — в пути, 2 — рядом, 3 — доставлено
        var step: Int
        var etaEpoch: Double
        var courier: String?
        var km: Double?
        var kitchen: String
        var dish: String
        var progress: Double

        var eta: Date { Date(timeIntervalSince1970: etaEpoch) }
        var minutesLeft: Int { max(0, Int((etaEpoch - Date().timeIntervalSince1970) / 60)) }
    }
    var orderId: Int
    var num: String
}

/// Снимок для виджетов FOOD (App Group)
struct FoodWidgetSnap: Codable {
    var hasSub = false
    var planTitle: String?
    var daysLeft = 0
    var mealsLeft = 0
    var ends: String?
    var kcal = 0.0, kcalTarget = 0.0
    var protein = 0.0, proteinTarget = 0.0
    var fat = 0.0, fatTarget = 0.0
    var carbs = 0.0, carbsTarget = 0.0
    var nextId: Int?
    var nextStatus: String?
    var nextStatusTitle: String?
    var nextSlot: String?
    var nextDate: String?
    var nextEta: Double?
    var nextDish: String?
    var updatedAt = Date()

    static let key = "food_snapshot_v1"
    static func load() -> FoodWidgetSnap? {
        guard let d = WidgetShared.defaults?.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(FoodWidgetSnap.self, from: d)
    }
    func save() {
        if let d = try? JSONEncoder().encode(self) { WidgetShared.defaults?.set(d, forKey: Self.key) }
    }
}

#if !WIDGET_EXT
@MainActor
enum FoodLive {
    private static var tokenTasks: [Int: Task<Void, Never>] = [:]
    private static var startTask: Task<Void, Never>?
    static let liveStatuses: Set<String> = ["accepted", "cooking", "packing", "ready", "picked", "on_way", "near"]

    /// Показать/обновить/закончить Live Activity по состоянию заказа с сервера
    static func sync(orderId: Int, num: String, state: OxionFoodAttributes.ContentState) async {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        let existing = Activity<OxionFoodAttributes>.activities.first { $0.attributes.orderId == orderId }
        let content = ActivityContent(state: state, staleDate: Date().addingTimeInterval(30 * 60), relevanceScore: 80)
        if state.status == "delivered" || state.status == "cancelled" {
            if let a = existing {
                await a.end(ActivityContent(state: state, staleDate: nil), dismissalPolicy: .after(Date().addingTimeInterval(15 * 60)))
            }
            return
        }
        guard liveStatuses.contains(state.status) else { return }
        if let a = existing {
            if a.content.state != state { await a.update(content) }
            watchToken(a, orderId: orderId)
            return
        }
        // если активность уже запустил сервер пушем — подхватим её токен
        do {
            let a = try Activity.request(attributes: OxionFoodAttributes(orderId: orderId, num: num), content: content, pushType: .token)
            watchToken(a, orderId: orderId)
        } catch {
            CrashReporter.mark("food.live.err \(error.localizedDescription)")
        }
    }

    private static func watchToken(_ a: Activity<OxionFoodAttributes>, orderId: Int) {
        guard tokenTasks[orderId] == nil else { return }
        tokenTasks[orderId] = Task {
            for await t in a.pushTokenUpdates {
                let hex = t.map { String(format: "%02x", $0) }.joined()
                let _: OK? = try? await API.call("/fd/orders/\(orderId)/la", method: "POST", body: ["token": hex, "sandbox": sandbox])
            }
        }
    }

    /// iOS 17.2+: сервер может сам запустить активность, когда заказ начали готовить
    static func registerPushToStart() {
        guard startTask == nil else { return }
        startTask = Task {
            for await t in Activity<OxionFoodAttributes>.pushToStartTokenUpdates {
                let hex = t.map { String(format: "%02x", $0) }.joined()
                let _: OK? = try? await API.call("/fd/la-start", method: "POST", body: ["token": hex, "sandbox": sandbox])
            }
        }
        // активности, запущенные сервером, — следим за их токенами
        for a in Activity<OxionFoodAttributes>.activities { watchToken(a, orderId: a.attributes.orderId) }
    }

    private static var sandbox: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    static func saveWidget(_ s: FoodWidgetSnap) {
        s.save()
        WidgetCenter.shared.reloadTimelines(ofKind: "ox.food.next")
        WidgetCenter.shared.reloadTimelines(ofKind: "ox.food.ration")
        WidgetCenter.shared.reloadTimelines(ofKind: "ox.food.sub")
    }
}
#endif
