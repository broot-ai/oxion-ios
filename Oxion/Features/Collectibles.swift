import SwiftUI

// MARK: - Коллекционные имена и монеты OXION (как коллекционные юзернеймы в Telegram)
// @имя → карточка «принадлежит такому-то» → «Предложить цену» → карточка в чате → владелец принимает → имя переходит.
// Монеты покупателя удерживаются сразу, при отказе или по сроку возвращаются. Комиссия OXION — 5%.

/// Монета OXION: лаймовый кружок с огоньком
struct OxCoin: View {
    var size: CGFloat = 16
    var body: some View {
        ZStack {
            Circle().fill(LinearGradient(colors: [Color(hex: 0xD4FF6A), Color(hex: 0x8FD61C)], startPoint: .topLeading, endPoint: .bottomTrailing))
            Image(systemName: "flame.fill").font(.system(size: size * 0.55, weight: .bold)).foregroundStyle(Color(hex: 0x14200A))
        }
        .frame(width: size, height: size)
        .accessibilityLabel("монет")
    }
}

enum Coins {
    static func fmt(_ n: Int) -> String {
        let f = NumberFormatter(); f.numberStyle = .decimal; f.groupingSeparator = " "; f.locale = Locale(identifier: "ru_RU")
        return f.string(from: NSNumber(value: n)) ?? String(n)
    }
    static func date(_ ms: Double?) -> String {
        guard let ms else { return "" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}

struct CollectibleInfo: Decodable {
    struct Owner: Decodable { let id: Int; let name: String; let photo: String? }
    struct Offers: Decodable { let best: Int?; let count: Int }
    let username: String
    let owner: Owner?
    let mine: Bool
    let price: Int?
    let acquired_at: Double?
    let fee: Double
    let hours: [Int]
    let balance: Int
    let my_offer: CollOffer?
    let offers: Offers?
}

struct CollOffer: Decodable, Identifiable {
    let id: Int
    let username: String
    let amount: Int
    let net: Int
    let expires_at: Double
    let status: String
    let buyer_id: Int
    let owner_id: Int
    let mine: Bool
    let to_me: Bool
    let chat_id: Int?
}

/// Открыть @имя: если оно коллекционное — карточка; иначе вызывающий делает своё
@MainActor
enum CollectibleCheck {
    static func info(_ username: String) async -> CollectibleInfo? {
        try? await API.call("/collectibles/\(username)")
    }
}

// MARK: карточка «@имя — коллекционное имя»

struct CollectibleSheet: View {
    let info: CollectibleInfo
    @State private var offering = false
    @State private var learn = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 14) {
            ZStack {
                Circle().fill(Color.lime).frame(width: 88, height: 88)
                Image(systemName: "at").font(.system(size: 44, weight: .bold)).foregroundStyle(Color.onLime)
            }
            .padding(.top, 28)
            .shadow(color: Color.lime.opacity(0.35), radius: 18)

            VStack(spacing: 4) {
                (Text("@\(info.username)").foregroundStyle(Color.limeInk).bold() + Text(" — коллекционное имя,\nкоторое принадлежит"))
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                if let o = info.owner {
                    HStack(spacing: 6) {
                        Avatar(url: API.media(o.photo), name: o.name, size: 24)
                        Text(info.mine ? "вам" : o.name).font(.headline)
                    }
                    .padding(.horizontal, 10).padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                }
            }

            if let p = info.price {
                (Text("Имя @\(info.username) получено \(Coins.date(info.acquired_at)) за ") + Text(Image(systemName: "flame.fill")).foregroundColor(Color.limeInk) + Text(" \(Coins.fmt(p)) монет."))
                    .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
            } else {
                Text("Имя выдано \(Coins.date(info.acquired_at)).").font(.subheadline).foregroundStyle(.secondary)
            }

            if let my = info.my_offer {
                Label("Ваше предложение: \(Coins.fmt(my.amount)) монет · до \(until(my.expires_at))", systemImage: "clock")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }
            if info.mine, let o = info.offers, o.count > 0 {
                Label("Предложений: \(o.count) · лучшее \(Coins.fmt(o.best ?? 0)) монет — они в чатах", systemImage: "tray.full")
                    .font(.footnote.weight(.semibold)).foregroundStyle(.secondary)
            }

            Spacer(minLength: 6)
            if !info.mine {
                Button { offering = true } label: {
                    Text(info.my_offer == nil ? "Предложить цену" : "Изменить предложение")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.glassProminent).tint(.lime).foregroundStyle(Color.onLime)
                .padding(.horizontal, 20)
            }
            Button("Подробнее") { learn = true }
                .font(.subheadline.weight(.semibold)).foregroundStyle(Color.limeInk)
                .padding(.bottom, 12)
        }
        .frame(maxWidth: .infinity)
        .presentationDetents([.height(info.mine ? 430 : 480)])
        .presentationDragIndicator(.visible)
        .sheet(isPresented: $offering) { CollectibleOfferSheet(info: info) { dismiss() } }
        .alert("Коллекционные имена", isPresented: $learn) {
            Button("Понятно", role: .cancel) {}
        } message: {
            Text("Короткие и красивые имена OXION, которые можно купить у владельца за монеты. Вы предлагаете цену — монеты замораживаются. Если владелец согласится, имя станет вашим основным, а прежнее освободится. Если откажется или выйдет срок — монеты вернутся. Комиссия OXION — \(Int(info.fee * 100))%.")
        }
    }

    private func until(_ ms: Double) -> String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM, HH:mm"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }
}

// MARK: «Предложить цену»

struct CollectibleOfferSheet: View {
    let info: CollectibleInfo
    var onSent: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @Environment(AppModel.self) private var model
    @State private var text = ""
    @State private var hours = 48
    @State private var sending = false
    @FocusState private var focus: Bool

    private var amount: Int { Int(text.filter(\.isNumber)) ?? 0 }
    private var net: Int { Int((Double(amount) * (1 - info.fee)).rounded(.down)) }
    private var enough: Bool { amount <= info.balance + (info.my_offer?.amount ?? 0) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    HStack(spacing: 10) {
                        OxCoin(size: 22)
                        TextField("Цена", text: $text)
                            .keyboardType(.numberPad)
                            .font(.title3.weight(.semibold))
                            .focused($focus)
                            .onChange(of: text) { _, v in
                                let d = String(v.filter(\.isNumber).prefix(10))
                                let f = d.isEmpty ? "" : Coins.fmt(Int(d) ?? 0)
                                if f != v { text = f }
                            }
                    }
                } header: { Text("Монет к предложению") } footer: {
                    if amount > 0 {
                        Text("Владелец получит \(Coins.fmt(net)) монет (комиссия OXION \(Int(info.fee * 100))%).")
                    } else {
                        Text("Сколько монет вы готовы заплатить за @\(info.username).")
                    }
                }
                Section {
                    Picker("Срок предложения", selection: $hours) {
                        ForEach(info.hours, id: \.self) { h in Text("\(h) \(RU.plural(h, "час", "часа", "часов"))").tag(h) }
                    }
                } footer: {
                    Text("Сколько времени у владельца, чтобы принять предложение. Когда срок выйдет, монеты вернутся автоматически.")
                }
                Section {
                    HStack {
                        Text("Ваш баланс")
                        Spacer()
                        OxCoin(size: 15)
                        Text(Coins.fmt(info.balance)).monospacedDigit().foregroundStyle(enough ? Color.secondary : Color.red)
                    }
                    if info.my_offer != nil {
                        Text("Прошлое предложение будет отменено, его монеты вернутся").font(.footnote).foregroundStyle(.secondary)
                    }
                    if model.me?.username?.lowercased() != nil, model.me?.username?.lowercased() != info.username.lowercased() {
                        Text("Если сделка состоится, @\(info.username) станет вашим основным именем вместо @\(model.me?.username ?? "")")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
            }
            .navigationTitle("Предложить цену")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button { Task { await send() } } label: {
                    HStack(spacing: 8) {
                        if sending { ProgressView().tint(Color.onLime) }
                        Text(amount > 0 ? "Предложить" : "Введите цену")
                        if amount > 0 { OxCoin(size: 18); Text(Coins.fmt(amount)).monospacedDigit() }
                    }
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 52)
                }
                .buttonStyle(.glassProminent).tint(.lime).foregroundStyle(Color.onLime)
                .disabled(amount < 10 || !enough || sending)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
            .onAppear { focus = true; if let m = info.my_offer { text = Coins.fmt(m.amount) } }
        }
    }

    private func send() async {
        struct R: Decodable { let offer: CollOffer; let balance: Int }
        sending = true
        defer { sending = false }
        do {
            let r: R = try await API.call("/collectibles/\(info.username)/offer", method: "POST", body: ["amount": amount, "hours": hours])
            Haptic.success()
            dismiss()
            onSent()
            OxAlert.show(icon: "checkmark.circle.fill", title: "Предложение отправлено",
                         message: "\(Coins.fmt(amount)) монет заморожены до ответа владельца. Карточка — в вашем чате с ним.")
            if let c = r.offer.chat_id, let mid = Optional(r.offer.id) {
                _ = mid
                model.chatOpen = AppModel.ChatOpen(chatId: c, msg: nil, summary: nil)
                model.selectedTab = .chats
            }
        } catch {
            OxAlert.error(error.localizedDescription)
        }
    }
}

// MARK: карточка предложения в чате

struct UnameOfferBubble: View {
    let card: JSONValue?
    let mine: Bool
    @State private var live: CollOffer?
    @State private var busy = false

    private var username: String { card?["username"]?.string ?? "" }
    private var amount: Int { card?["amount"]?.int ?? 0 }
    private var net: Int { card?["net"]?.int ?? 0 }
    private var offerId: Int { card?["offer_id"]?.int ?? 0 }
    private var status: String { live?.status ?? card?["status"]?.string ?? "pending" }
    private var expires: Double { live?.expires_at ?? card?["expires_at"]?.number ?? 0 }
    private var pending: Bool { status == "pending" && expires > Date().timeIntervalSince1970 * 1000 }

    var body: some View {
        VStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous).fill(Color.lime).frame(width: 64, height: 64)
                Image(systemName: "at").font(.system(size: 34, weight: .bold)).foregroundStyle(Color.onLime)
            }
            .padding(.top, 14)
            Group {
                if mine {
                    Text("Вы предложили **\(Coins.fmt(amount)) монет** за имя **@\(username)**")
                } else {
                    Text("\(card?["buyer"]?.string ?? "Собеседник") предлагает вам **\(Coins.fmt(amount)) монет** за ваше имя **@\(username)**")
                }
            }
            .font(.subheadline).multilineTextAlignment(.center)
            statusLine.font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if pending && !mine {
                HStack(spacing: 8) {
                    Button { Task { await act("reject") } } label: {
                        Label("Отклонить", systemImage: "xmark.circle.fill").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.glass)
                    Button { confirmSale() } label: {
                        Label("Принять", systemImage: "checkmark.circle.fill").font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.8)
                            .frame(maxWidth: .infinity, minHeight: 38)
                    }
                    .buttonStyle(.glassProminent).tint(.lime).foregroundStyle(Color.onLime)
                }
                .disabled(busy)
            } else if pending && mine {
                Button { Task { await act("cancel") } } label: {
                    Text("Отменить предложение").font(.caption.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 30)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .disabled(busy)
            }
        }
        .padding(.horizontal, 14).padding(.bottom, 14)
        .frame(width: 270)
        .task(id: offerId) { await refresh() }
    }

    @ViewBuilder private var statusLine: some View {
        switch status {
        case "accepted": Label(mine ? "Имя @\(username) теперь ваше" : "Вы продали @\(username) за \(Coins.fmt(amount)) монет", systemImage: "checkmark.seal.fill").foregroundStyle(Color.limeInk)
        case "rejected": Label("Предложение отклонено · монеты возвращены", systemImage: "xmark.circle")
        case "cancelled": Label("Предложение отменено · монеты возвращены", systemImage: "arrow.uturn.backward")
        case "void": Label("Имя уже продано другому · монеты возвращены", systemImage: "arrow.uturn.backward")
        default:
            if pending {
                Text(mine ? "Монеты заморожены до \(until)" : "Вы получите \(Coins.fmt(net)) монет после комиссии. Предложение действует до \(until)")
            } else {
                Label("Срок предложения истёк · монеты возвращены", systemImage: "clock.badge.xmark")
            }
        }
    }

    private var until: String {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM, HH:mm"
        return f.string(from: Date(timeIntervalSince1970: expires / 1000))
    }

    private func confirmSale() {
        OxAlert.confirm(icon: "at", tint: .lime, title: "Подтвердите продажу",
                        message: "Продать @\(username) пользователю \(card?["buyer"]?.string ?? "") за \(Coins.fmt(amount)) монет? Вы получите \(Coins.fmt(net)) монет после комиссии. Имя сразу перейдёт к покупателю.",
                        action: "Продать", destructive: false) {
            Task { await act("accept") }
        }
    }

    private func refresh() async {
        struct R: Decodable { let offer: CollOffer }
        guard offerId > 0, let r: R = try? await API.call("/collectibles/offers/\(offerId)") else { return }
        live = r.offer
    }

    private func act(_ a: String) async {
        struct R: Decodable { let offer: CollOffer; let balance: Int? }
        busy = true
        defer { busy = false }
        do {
            let r: R = try await API.call("/collectibles/offers/\(offerId)/\(a)", method: "POST")
            withAnimation(.snappy) { live = r.offer }
            Haptic.success()
            if a == "accept" {
                OxAlert.show(icon: "checkmark.seal.fill", title: "Имя продано", message: "Вы получили \(Coins.fmt(net)) монет")
            }
        } catch {
            OxAlert.error(error.localizedDescription)
            await refresh()
        }
    }
}

// MARK: баланс и история монет

struct CoinsView: View {
    struct Item: Decodable, Hashable { let delta: Int; let reason: String; let at: Double }
    struct R: Decodable { let balance: Int; let held: Int; let items: [Item] }
    @State private var data: R?

    var body: some View {
        List {
            Section {
                VStack(spacing: 6) {
                    HStack(spacing: 8) {
                        OxCoin(size: 34)
                        Text(Coins.fmt(data?.balance ?? 0)).font(.system(size: 40, weight: .bold, design: .rounded)).monospacedDigit()
                            .contentTransition(.numericText())
                    }
                    Text("Монеты OXION").font(.subheadline).foregroundStyle(.secondary)
                    if let h = data?.held, h > 0 {
                        Label("\(Coins.fmt(h)) заморожено в предложениях", systemImage: "snowflake").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity).padding(.vertical, 10)
                .listRowBackground(Color.clear)
            } footer: {
                Text("Монетами можно купить коллекционное имя у владельца. Пополнение появится позже, вывода монет нет.")
            }
            if let items = data?.items, !items.isEmpty {
                Section("История") {
                    ForEach(items, id: \.self) { i in
                        HStack {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(title(i.reason))
                                Text(Coins.date(i.at)).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if i.delta != 0 {
                                Text((i.delta > 0 ? "+" : "−") + Coins.fmt(abs(i.delta))).monospacedDigit().fontWeight(.semibold)
                                    .foregroundStyle(i.delta > 0 ? Color.limeInk : .primary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Баланс")
        .task { data = try? await API.call("/coins") }
        .refreshable { data = try? await API.call("/coins") }
    }

    private func title(_ r: String) -> String {
        switch r {
        case "offer_hold": "Предложение за имя (заморожено)"
        case "offer_refund": "Возврат за предложение"
        case "sale": "Продажа имени"
        case "bought": "Покупка имени"
        case "admin": "Начисление от OXION"
        default: r
        }
    }
}

/// «Баланс: 🪙 1 234 ›» под именем в своём профиле
struct CoinBalanceChip: View {
    /// готовое число (демо) — тогда сервер не спрашиваем
    var preset: Int? = nil
    var onTap: () -> Void
    @State private var balance: Int?
    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 5) {
                Text("Баланс:").foregroundStyle(.secondary)
                OxCoin(size: 14)
                Text(balance.map(Coins.fmt) ?? "…").fontWeight(.semibold).monospacedDigit()
                Image(systemName: "chevron.right").font(.caption2.weight(.bold)).foregroundStyle(.tertiary)
            }
            .font(.footnote)
            .padding(.horizontal, 12).frame(height: 30)
            .background(Color.primary.opacity(0.07), in: Capsule())
        }
        .buttonStyle(.plain)
        .task {
            struct R: Decodable { let balance: Int }
            if let preset { balance = preset; return }
            if let r: R = try? await API.call("/coins") { balance = r.balance }
        }
    }
}

// MARK: администратор

struct AdminCollectiblesView: View {
    struct Item: Decodable, Hashable { let username: String; let owner_id: Int; let owner: String; let price: Int?; let acquired_at: Double? }
    struct R: Decodable { let items: [Item] }
    @State private var items: [Item] = []
    @State private var name = ""
    @State private var ownerId = ""
    @State private var price = ""
    @State private var grantUser = ""
    @State private var grantAmount = ""

    var body: some View {
        List {
            Section {
                TextField("Имя, например monk", text: $name).textInputAutocapitalization(.never).autocorrectionDisabled()
                TextField("ID владельца (если имя свободно)", text: $ownerId).keyboardType(.numberPad)
                TextField("Цена покупки для истории (необязательно)", text: $price).keyboardType(.numberPad)
                Button("Сделать коллекционным") { Task { await add() } }
                    .disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            } header: { Text("Новое коллекционное имя") } footer: {
                Text("Если имя уже занято — оно остаётся у владельца. Если свободно — станет основным именем пользователя с указанным ID.")
            }
            Section {
                TextField("ID пользователя", text: $grantUser).keyboardType(.numberPad)
                TextField("Сумма (минус — списать)", text: $grantAmount).keyboardType(.numbersAndPunctuation)
                Button("Начислить монеты") { Task { await grant() } }
                    .disabled(Int(grantUser) == nil || Int(grantAmount) == nil)
            } header: { Text("Монеты") }
            Section("Коллекционные (\(items.count))") {
                ForEach(items, id: \.self) { i in
                    VStack(alignment: .leading, spacing: 2) {
                        Text("@" + i.username).font(.headline)
                        Text("\(i.owner) · ID \(i.owner_id)" + (i.price.map { " · \(Coins.fmt($0)) монет" } ?? "")).font(.caption).foregroundStyle(.secondary)
                    }
                    .swipeActions {
                        Button(role: .destructive) { Task { await remove(i.username) } } label: { Label("Снять", systemImage: "trash") }
                    }
                }
            }
        }
        .navigationTitle("Коллекционные имена")
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async { if let r: R = try? await API.call("/admin/collectibles") { items = r.items } }
    private func add() async {
        var b: [String: Any] = ["username": name.trimmingCharacters(in: .whitespaces)]
        if let o = Int(ownerId) { b["owner_id"] = o }
        if let p = Int(price) { b["price"] = p }
        do { let _: OK = try await API.call("/admin/collectibles", method: "POST", body: b); name = ""; ownerId = ""; price = ""; Haptic.success(); await load() }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func remove(_ u: String) async {
        do { let _: OK = try await API.call("/admin/collectibles/\(u)", method: "DELETE"); await load() }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func grant() async {
        struct G: Decodable { let balance: Int }
        do {
            let r: G = try await API.call("/admin/coins", method: "POST", body: ["user_id": Int(grantUser) ?? 0, "delta": Int(grantAmount) ?? 0])
            Haptic.success()
            OxAlert.show(icon: "checkmark.circle.fill", title: "Готово", message: "Баланс пользователя: \(Coins.fmt(r.balance)) монет")
            grantAmount = ""
        } catch { OxAlert.error(error.localizedDescription) }
    }
}


/// Просто число монет (для строки «Монеты» в настройках)
struct CoinBalanceText: View {
    @State private var balance: Int?
    var body: some View {
        Text(balance.map(Coins.fmt) ?? " ").foregroundStyle(.secondary).monospacedDigit()
            .task {
                struct R: Decodable { let balance: Int }
                if let r: R = try? await API.call("/coins") { balance = r.balance }
            }
    }
}
