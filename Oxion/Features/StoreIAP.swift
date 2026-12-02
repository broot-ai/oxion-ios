import SwiftUI
import StoreKit

/// Все покупки OXION через App Store (StoreKit 2): PRO для тренеров, Premium и подарки Premium.
/// Каждую транзакцию проверяет сервер: приложение отправляет подписанную Apple транзакцию (JWS) на /iap/apple.
/// Оплата идёт с Apple ID — в окне покупки iOS сама предлагает карту из Apple Pay.
@MainActor
@Observable
final class ProStore {
    static let shared = ProStore()
    static let productId = "ru.oxion.app.pro.month"

    var product: Product?
    var loaded = false
    var busy = false
    var activeUntil: Date?
    /// PRO получен от организатора «Семейного доступа», а не куплен самим пользователем
    var familyShared = false
    /// Подписку можно разделить с семьёй (включается в App Store Connect у продукта)
    var familyShareable: Bool { product?.isFamilyShareable ?? false }
    private var listener: Task<Void, Never>?
    private var cache: [String: Product] = [:]

    struct IapReply: Decodable {
        struct Gift: Decodable { let chatId: Int?; let messageId: Int?; let until: Double? }
        let ok: Bool?; let expiresAt: Double?; let paidUntil: Double?; let premium: Bool?; let gift: Gift?
    }

    /// Слушать продления, возвраты и покупки, завершённые вне приложения
    func start() {
        guard listener == nil else { return }
        listener = Task {
            for await update in StoreKit.Transaction.updates {
                _ = await self.handle(update)
            }
        }
        // незавершённые транзакции (например, приложение закрылось во время покупки)
        Task {
            for await r in StoreKit.Transaction.unfinished { _ = await self.handle(r) }
        }
    }

    func load() async {
        start()
        product = await products([Self.productId]).first
        loaded = true
        for await r in StoreKit.Transaction.currentEntitlements {
            if case .verified(let t) = r, t.productID == Self.productId, t.revocationDate == nil {
                activeUntil = t.expirationDate
                familyShared = t.ownershipType == .familyShared
            }
        }
    }

    /// Товары App Store по id (с кэшем)
    func products(_ ids: [String]) async -> [Product] {
        let missing = ids.filter { cache[$0] == nil }
        if !missing.isEmpty, let list = try? await Product.products(for: missing) {
            for p in list { cache[p.id] = p }
        }
        return ids.compactMap { cache[$0] }
    }

    @discardableResult
    func buy() async -> Bool {
        if product == nil { await load() }
        guard let product else { unavailable(); return false }
        return await purchase(product) != nil
    }

    /// Купить любой товар. token — appAccountToken (для подарка: по нему сервер находит получателя)
    func purchase(_ product: Product, token: UUID? = nil) async -> IapReply? {
        busy = true
        defer { busy = false }
        do {
            var opts: Set<Product.PurchaseOption> = []
            if let token { opts.insert(.appAccountToken(token)) }
            let result = try await product.purchase(options: opts)
            switch result {
            case .success(let v):
                return await handle(v)
            case .pending:
                OxAlert.show(icon: "hourglass", title: "Покупка ожидает подтверждения", message: "Например, одобрения через «Семейный доступ». Мы начислим её, как только Apple подтвердит оплату.")
            case .userCancelled:
                break
            @unknown default:
                break
            }
        } catch {
            OxAlert.error(error.localizedDescription)
        }
        return nil
    }

    func unavailable() {
        OxAlert.show(icon: "bag.badge.questionmark", tint: .orange, title: "Покупка недоступна",
                     message: "Не удалось связаться с App Store. Проверьте интернет и вход в Apple ID и попробуйте ещё раз.")
    }

    func restore() async {
        busy = true
        defer { busy = false }
        do { try await AppStore.sync() } catch { OxAlert.error(error.localizedDescription); return }
        var found = false
        for await r in StoreKit.Transaction.currentEntitlements {
            found = (await handle(r)) != nil || found
        }
        await PremiumStatus.shared.refresh(force: true)
        OxAlert.show(icon: found ? "checkmark.seal.fill" : "info.circle.fill",
                     title: found ? "Покупки восстановлены" : "Активных подписок нет")
    }

    /// Отправить транзакцию на сервер и завершить её
    private func handle(_ r: VerificationResult<StoreKit.Transaction>) async -> IapReply? {
        guard case .verified(let t) = r else { return nil }
        do {
            let reply: IapReply = try await API.call("/iap/apple", method: "POST",
                                                     body: ["jws": r.jwsRepresentation, "family": t.ownershipType == .familyShared])
            if t.productID == Self.productId {
                activeUntil = t.expirationDate
                familyShared = t.ownershipType == .familyShared
            }
            if reply.premium == true { PremiumStatus.shared.active = true }
            await t.finish()
            return reply
        } catch {
            // сервер недоступен — не завершаем транзакцию, StoreKit пришлёт её снова
            return nil
        }
    }
}

/// Обязательная информация о подписке рядом с кнопкой покупки (App Review 3.1.2):
/// срок, цена, автопродление, как отменить, ссылки на Условия и Политику, «Восстановить покупки».
struct SubscriptionTerms: View {
    var product: Product?
    var fallbackTitle: String = "Подписка"
    @State private var open: LegalDoc?
    @State private var store = ProStore.shared

    private var periodText: String {
        guard let p = product?.subscription?.subscriptionPeriod else { return "" }
        let n = p.value
        switch p.unit {
        case .day: return n == 7 ? "неделю" : "\(n) дн."
        case .week: return n == 1 ? "неделю" : "\(n) нед."
        case .month: return n == 1 ? "месяц" : n == 12 ? "год" : "\(n) мес."
        case .year: return n == 1 ? "год" : "\(n) г."
        @unknown default: return ""
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let product {
                Text("\(product.displayName) — \(product.displayPrice) за \(periodText). Автопродление.")
                    .font(.caption.weight(.semibold))
            }
            Text("Оплата спишется с Apple ID при подтверждении покупки. Подписка продлевается автоматически на тот же срок, если отключить автопродление не позднее чем за 24 часа до конца периода. Управлять и отменить: Настройки → Apple ID → Подписки.")
                .font(.caption2)
                .foregroundStyle(Color.oxHint)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 14) {
                Button("Условия") { open = .terms }
                Button("Конфиденциальность") { open = .privacy }
                Spacer()
                Button("Восстановить покупки") { Task { await store.restore() } }
            }
            .font(.caption.weight(.semibold))
            .tint(Color.limeInk)
        }
        .sheet(item: $open) { d in NavigationStack { LegalDocView(doc: d) } }
    }
}

/// Блок покупки для экрана PRO
struct ProPurchaseBlock: View {
    @State private var store = ProStore.shared
    var onDone: () -> Void = {}

    var body: some View {
        VStack(spacing: 10) {
            Button {
                Task { if await store.buy() { onDone() } }
            } label: {
                HStack(spacing: 8) {
                    if store.busy { ProgressView() } else { Image(systemName: "apple.logo") }
                    Text(store.product.map { "Оформить PRO · \($0.displayPrice)" } ?? "Оформить PRO")
                }
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.regular).lineLimit(1).minimumScaleFactor(0.7)
            .disabled(store.busy)

            if store.familyShared {
                Label("PRO доступен через «Семейный доступ»", systemImage: "person.3.fill")
                    .font(.footnote.weight(.semibold)).foregroundStyle(Color.limeInk)
            } else if store.familyShareable {
                Label("Можно разделить с семьёй — до 5 человек в «Семейном доступе»", systemImage: "person.3")
                    .font(.caption).foregroundStyle(Color.oxHint)
            }
            if let until = store.activeUntil {
                Text("Подписка активна до \(until.formatted(date: .abbreviated, time: .omitted))")
                    .font(.caption).foregroundStyle(Color.oxHint)
            }
            SubscriptionTerms(product: store.product, fallbackTitle: "PRO")
        }
        .task { if !store.loaded { await store.load() } }
    }
}
