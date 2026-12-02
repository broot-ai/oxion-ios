import SwiftUI

/// Оформление заказа в магазине (физические товары): самовывоз из точки магазина,
/// оплата при получении (если магазин разрешает) или картой онлайн через ЮKassa.
/// Это реальные товары, поэтому оплата идёт мимо App Store — так требует правило 3.1.3(e).
struct ShopCheckoutSheet: View {
    var onDone: () -> Void

    private struct Point: Decodable, Identifiable, Hashable { let id: Int; let name: String?; let address: String?; let hours: String? }
    private struct Store: Decodable, Identifiable {
        let storeId: Int
        let storeName: String?
        let pickup: Bool?
        let cashOnPickup: Bool?
        let itemsKop: Int?
        let points: [Point]?
        var id: Int { storeId }
    }
    private struct Cart: Decodable { let stores: [Store]; let itemsKop: Int }
    private struct Meta: Decodable { let onlinePay: Bool? }
    private struct Result: Decodable {
        struct Order: Decodable { let num: String?; let storeName: String? }
        let checkoutId: String
        let payMethod: String
        let totalKop: Int?
        let orders: [Order]?
    }
    private struct Pay: Decodable { let status: String?; let confirmationUrl: String? }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var cart: Cart?
    @State private var online = false
    @State private var points: [Int: Int] = [:]
    @State private var name = ""
    @State private var phone = ""
    @State private var payOnPickup = true
    @State private var busy = false
    @State private var error: String?
    @State private var idem = UUID().uuidString

    private var stores: [Store] { (cart?.stores ?? []).filter { $0.pickup == true && !($0.points ?? []).isEmpty } }
    private var skipped: [Store] { (cart?.stores ?? []).filter { !($0.pickup == true && !($0.points ?? []).isEmpty) } }
    private var cashAllowed: Bool { !stores.isEmpty && stores.allSatisfy { $0.cashOnPickup == true } }
    private var total: Int { stores.reduce(0) { $0 + ($1.itemsKop ?? 0) } }

    var body: some View {
        NavigationStack {
            Form {
                if cart == nil {
                    ProgressView().frame(maxWidth: .infinity)
                } else if stores.isEmpty {
                    ContentUnavailableView("Нечего оформить", systemImage: "cart",
                                           description: Text("Самовывоз недоступен для товаров в корзине."))
                } else {
                    ForEach(stores) { st in
                        Section(st.storeName ?? "Магазин") {
                            Picker("Где забрать", selection: Binding(get: { points[st.storeId] ?? st.points?.first?.id ?? 0 },
                                                                    set: { points[st.storeId] = $0 })) {
                                ForEach(st.points ?? []) { p in
                                    Text([p.name, p.address].compactMap { $0 }.joined(separator: " · ")).tag(p.id)
                                }
                            }
                            .pickerStyle(.navigationLink)
                            if let p = (st.points ?? []).first(where: { $0.id == (points[st.storeId] ?? st.points?.first?.id) }), let h = p.hours, !h.isEmpty {
                                Label(h, systemImage: "clock").font(.footnote).foregroundStyle(.secondary)
                            }
                            LabeledContent("Сумма", value: rub(st.itemsKop))
                        }
                    }
                    if !skipped.isEmpty {
                        Section {
                            Text("Не войдут в заказ (у магазина нет самовывоза): \(skipped.compactMap { $0.storeName }.joined(separator: ", "))")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    Section("Получатель") {
                        TextField("Имя", text: $name).textContentType(.name)
                        TextField("Телефон", text: $phone).keyboardType(.phonePad).textContentType(.telephoneNumber)
                    }
                    Section {
                        if cashAllowed { Toggle("Оплата при получении", isOn: $payOnPickup) }
                        if !(cashAllowed && payOnPickup) {
                            Label(online ? "Оплата картой онлайн через ЮKassa" : "Онлайн-оплата сейчас недоступна", systemImage: "creditcard")
                                .foregroundStyle(online ? Color.primary : Color.red)
                        }
                    } header: { Text("Оплата") } footer: {
                        Text("Товары резервируются за вами. Отменить заказ можно в разделе «Мои заказы», пока магазин его не собрал.")
                    }
                    if let error { Section { Text(error).foregroundStyle(.red) } }
                }
            }
            .navigationTitle("Оформление")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            }
            .safeAreaInset(edge: .bottom) {
                if !stores.isEmpty {
                    Button { Task { await submit() } } label: {
                        HStack { if busy { ProgressView().tint(Color.onLime) }; Text("Оформить · \(rub(total))").font(.headline) }
                            .frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.glassProminent).tint(Color.lime).foregroundStyle(Color.onLime).controlSize(.large)
                    .disabled(busy || name.trimmingCharacters(in: .whitespaces).isEmpty || phone.filter(\.isNumber).count < 10 || (!(cashAllowed && payOnPickup) && !online))
                    .padding(.horizontal, 16).padding(.bottom, 8)
                }
            }
            .task { await load() }
        }
    }

    private func load() async {
        cart = try? await API.call("/m/cart")
        online = ((try? await API.call("/m/meta") as Meta)?.onlinePay) ?? false
        if !cashAllowed { payOnPickup = false }
    }

    private func submit() async {
        busy = true
        defer { busy = false }
        error = nil
        let groups: [[String: Any]] = stores.map { ["store_id": $0.storeId, "method": "pickup", "point_id": points[$0.storeId] ?? $0.points?.first?.id ?? 0] }
        do {
            let r: Result = try await API.call("/m/checkout", method: "POST", body: [
                "groups": groups, "pay_method": (cashAllowed && payOnPickup) ? "on_pickup" : "online",
                "name": name, "phone": phone, "idem": idem,
            ])
            if r.payMethod == "online" {
                let p: Pay = try await API.call("/m/checkouts/\(r.checkoutId)/pay", method: "POST")
                if let s = p.confirmationUrl, let u = URL(string: s) { openURL(u) }
            }
            Haptic.success()
            dismiss()
            OxAlert.show(icon: "bag.fill.badge.plus", title: "Заказ оформлен",
                         message: (r.orders ?? []).compactMap { $0.num }.map { "№ \($0)" }.joined(separator: ", ") + (r.payMethod == "online" ? ". После оплаты магазин начнёт собирать заказ." : ". Оплата при получении."))
            onDone()
        } catch {
            self.error = error.localizedDescription
            idem = UUID().uuidString
        }
    }
}
