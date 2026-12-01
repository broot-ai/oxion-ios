import SwiftUI

// MARK: - OXION FOOD: модели (ответы сервера /api/fd/…)

struct FDMacros: Decodable, Equatable {
    var kcal: Double = 0
    var protein: Double = 0
    var fat: Double = 0
    var carbs: Double = 0
}

struct FDPlan: Decodable, Identifiable, Equatable {
    let id: Int
    let code: String
    let title: String
    let priceKop: Int
    let days: Int
    let mealsPerDay: Int
    let meals: Int
    let features: [String]
    let canSwap: Bool
    let custom: Bool
    var active: Bool? = true
    var sort: Int? = 0
}

struct FDAddress: Decodable, Identifiable, Equatable {
    let id: Int
    var label: String?
    var address: String
    var entrance: String?
    var floor: String?
    var flat: String?
    var comment: String?
    var lat: Double?
    var lon: Double?

    var short: String {
        var p = [address]
        if let f = flat, !f.isEmpty { p.append("кв. " + f) }
        return p.joined(separator: ", ")
    }
}

struct FDPayRef: Decodable, Equatable {
    let id: String
    let status: String
    let confirmationUrl: String?
    let amountKop: Int?
    let kind: String?
}

struct FDSub: Decodable, Identifiable, Equatable {
    let id: Int
    let status: String
    let statusTitle: String
    let plan: FDPlan?
    let periods: Int?
    let starts: String?
    let ends: String?
    let daysLeft: Int
    let mealsTotal: Int
    let mealsUsed: Int
    let mealsLeft: Int
    let slot: String?
    let weekdays: [Int]
    let autoRenew: Bool
    let priceKop: Int
    let creditKop: Int?
    let pausedFrom: String?
    let address: FDAddress?
    let payment: FDPayRef?
}

struct FDProfile: Decodable, Equatable {
    var sex: String?
    var age: Double?
    var height: Double?
    var weight: Double?
    var targetWeight: Double?
    var activity: String?
    var trainings: Double?
    var goal: String?
    var allergies: [String] = []
    var intolerances: [String] = []
    var prefs: [String] = []
    var excluded: [String] = []
    var kcal: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var custom: Bool?
    var suggested: FDMacros?
}

struct FDRef: Decodable, Equatable, Hashable { let id: Int; let name: String }

struct FDDish: Decodable, Identifiable, Equatable {
    let id: Int
    let title: String
    var about: String?
    var photo: String?
    var grams: Double?
    var kcal: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var ingredients: String?
    var allergens: [String]?
    var tags: [String]?
    var meal: String?
    var priceKop: Int?
    var available: Bool?
    var restaurant: FDRef?
    var fav: Bool?
    var hidden: Bool?
}

struct FDMealDish: Decodable, Equatable {
    let id: Int
    let title: String
    var photo: String?
    var grams: Double?
    var kcal: Double?
    var protein: Double?
    var fat: Double?
    var carbs: Double?
    var ingredients: String?
    var allergens: [String]?
    var restaurant: String?
}

struct FDMeal: Decodable, Identifiable, Equatable {
    let id: Int
    let meal: String
    let mealTitle: String
    let status: String
    let orderId: Int?
    let orderStatus: String?
    let orderStatusTitle: String?
    let slot: String?
    let replaced: Bool?
    let dish: FDMealDish
}

struct FDDay: Decodable, Equatable {
    let date: String
    let meals: [FDMeal]
    let eaten: FDMacros
    let planned: FDMacros
    let target: FDMacros
}

struct FDLoc: Decodable, Equatable { let lat: Double; let lon: Double; let at: Double }
struct FDRest: Decodable, Equatable { let id: Int; let name: String; var address: String?; var lat: Double?; var lon: Double?; var photo: String? }
struct FDCourier: Decodable, Equatable { let id: Int; let name: String?; var photo: String?; var phone: String? }
struct FDOrderItem: Decodable, Equatable, Identifiable {
    var id: String { "\(dishId ?? 0)-\(meal ?? "")-\(title)" }
    let dishId: Int?
    let title: String
    let meal: String?
    var photo: String?
    var kcal: Double?
    var grams: Double?
}
struct FDEvent: Decodable, Equatable { let status: String; let title: String; let at: Double; let note: String? }
struct FDFlow: Decodable, Equatable { let key: String; let title: String }

struct FDOrder: Decodable, Identifiable, Equatable {
    let id: Int
    let num: String?
    let date: String
    let slot: String?
    let status: String
    let statusTitle: String
    let etaAt: Double?
    let totalKop: Int?
    let address: FDAddress?
    let restaurant: FDRest?
    let courier: FDCourier?
    let courierLoc: FDLoc?
    let distanceKm: Double?
    let items: [FDOrderItem]
    let events: [FDEvent]
    let flow: [FDFlow]

    var eta: Date? { etaAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
    var finished: Bool { status == "delivered" || status == "cancelled" }
    var onTheWay: Bool { ["picked", "on_way", "near"].contains(status) }
}

struct FDOrderResp: Decodable { let order: FDOrder; let live: OxionFoodAttributes.ContentState? }

struct FDRoles: Decodable, Equatable {
    struct K: Decodable, Equatable, Identifiable { let id: Int; let name: String; let status: String }
    let admin: Bool
    let courier: Bool
    let kitchens: [K]
}

struct FDHome: Decodable, Equatable {
    let sub: FDSub?
    let profile: FDProfile?
    let today: FDDay
    let next: FDOrder?
    let roles: FDRoles
    let date: String
}

enum FD {
    static let meals: [(String, String)] = [("breakfast", "Завтрак"), ("lunch", "Обед"), ("dinner", "Ужин"), ("snack", "Перекус"), ("any", "Любой")]
    static let allergens: [(String, String)] = [("gluten", "Глютен"), ("lactose", "Лактоза"), ("nuts", "Орехи"), ("peanut", "Арахис"), ("eggs", "Яйца"),
                                                 ("fish", "Рыба"), ("seafood", "Морепродукты"), ("soy", "Соя"), ("sesame", "Кунжут"), ("celery", "Сельдерей"),
                                                 ("mustard", "Горчица"), ("honey", "Мёд"), ("citrus", "Цитрусы")]
    static let goals: [(String, String, String)] = [("lose", "Похудение", "flame"), ("gain", "Набор массы", "dumbbell.fill"), ("keep", "Поддержание", "equal.circle"),
                                                    ("balance", "Сбалансированно", "leaf.fill"), ("sport", "Спортивное", "figure.run")]
    static let activity: [(String, String)] = [("low", "Сидячий образ жизни"), ("light", "Немного движения"), ("mid", "Тренировки 3–4 раза"),
                                               ("high", "Тренировки 5–6 раз"), ("max", "Тяжёлый физический труд")]
    static let slots = ["07:00-09:00", "09:00-11:00", "11:00-13:00", "12:00-14:00", "14:00-16:00", "18:00-20:00", "20:00-22:00"]
    static let weekdays = ["Пн", "Вт", "Ср", "Чт", "Пт", "Сб", "Вс"]

    static func allergen(_ k: String) -> String { allergens.first { $0.0 == k }?.1 ?? k }
    static func mealTitle(_ k: String?) -> String { meals.first { $0.0 == k }?.1 ?? "Блюдо" }
    static func mealIcon(_ k: String?) -> String {
        switch k { case "breakfast": "sunrise.fill"; case "lunch": "sun.max.fill"; case "dinner": "moon.stars.fill"; default: "leaf.fill" }
    }

    static func rub(_ kop: Int) -> String {
        let f = NumberFormatter()
        f.numberStyle = .decimal
        f.groupingSeparator = " "
        f.maximumFractionDigits = kop % 100 == 0 ? 0 : 2
        return (f.string(from: NSNumber(value: Double(kop) / 100)) ?? "\(kop / 100)") + " ₽"
    }
    static func n(_ v: Double?) -> String { "\(Int((v ?? 0).rounded()))" }

    static let ymd: DateFormatter = {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX"); return f
    }()
    static func day(_ s: String?) -> String {
        guard let s, let d = ymd.date(from: s) else { return s ?? "" }
        if Calendar.current.isDateInToday(d) { return "Сегодня" }
        if Calendar.current.isDateInTomorrow(d) { return "Завтра" }
        if Calendar.current.isDateInYesterday(d) { return "Вчера" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMMM"
        return f.string(from: d)
    }
    static func time(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
    static func statusIcon(_ s: String) -> String {
        switch s {
        case "placed": "doc.text.fill"
        case "accepted": "checkmark.circle.fill"
        case "cooking": "frying.pan.fill"
        case "packing": "shippingbox.fill"
        case "ready": "bag.fill"
        case "picked", "on_way": "scooter"
        case "near": "location.fill"
        case "delivered": "house.fill"
        default: "xmark.circle.fill"
        }
    }

    // тёмная основа раздела
    static let bg = Color(hex: 0x0B0C0E)
    static let surface = Color.white.opacity(0.06)
    static let stroke = Color.white.opacity(0.08)
    static let pColor = Color(hex: 0x5AC8FA)
    static let fColor = Color(hex: 0xFFB340)
    static let cColor = Color(hex: 0xBF8CFF)
}

/// Карточка раздела: графит + тонкая обводка
struct FDCard<Content: View>: View {
    var padding: CGFloat = 16
    @ViewBuilder var content: Content
    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(FD.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(FD.stroke, lineWidth: 1))
    }
}

struct FDPrimaryButton: View {
    let title: String
    var icon: String? = nil
    var busy = false
    let action: () -> Void
    var body: some View {
        Button { Haptic.tap(.medium); action() } label: {
            HStack(spacing: 8) {
                if busy { ProgressView().tint(.black) }
                else if let icon { Image(systemName: icon) }
                Text(title)
            }
            .font(.headline)
            .foregroundStyle(Color.black)
            .frame(maxWidth: .infinity)
            .frame(height: 54)
            .background(Color.lime, in: Capsule())
        }
        .buttonStyle(.plain)
        .disabled(busy)
    }
}

// MARK: - Хранилище раздела (главная, виджеты, Live Activity)

@MainActor
@Observable
final class FoodStore {
    static let shared = FoodStore()
    var home: FDHome?
    var error: String?
    var loading = false

    func load() async {
        loading = true
        defer { loading = false }
        do {
            let h: FDHome = try await API.call("/fd/home")
            withAnimation(.spring(duration: 0.5)) { home = h; error = nil }
            publish(h)
            FoodLive.registerPushToStart()
        } catch { self.error = error.localizedDescription }
    }

    /// виджеты + Live Activity активной доставки
    func publish(_ h: FDHome) {
        var s = FoodWidgetSnap()
        if let sub = h.sub, sub.status == "active" || sub.status == "paused" {
            s.hasSub = true; s.planTitle = sub.plan?.title; s.daysLeft = sub.daysLeft; s.mealsLeft = sub.mealsLeft; s.ends = sub.ends
        }
        s.kcal = h.today.eaten.kcal; s.kcalTarget = h.today.target.kcal
        s.protein = h.today.eaten.protein; s.proteinTarget = h.today.target.protein
        s.fat = h.today.eaten.fat; s.fatTarget = h.today.target.fat
        s.carbs = h.today.eaten.carbs; s.carbsTarget = h.today.target.carbs
        if let n = h.next {
            s.nextId = n.id; s.nextStatus = n.status; s.nextStatusTitle = n.statusTitle; s.nextSlot = n.slot; s.nextDate = n.date
            s.nextEta = n.etaAt.map { $0 / 1000 }; s.nextDish = n.items.map(\.title).joined(separator: ", ")
        }
        FoodLive.saveWidget(s)
        if let n = h.next { Task { await self.syncLive(n.id) } }
    }

    func syncLive(_ orderId: Int) async {
        guard let r: FDOrderResp = try? await API.call("/fd/orders/\(orderId)"), let live = r.live else { return }
        await FoodLive.sync(orderId: r.order.id, num: r.order.num ?? "", state: live)
    }
}
