import SwiftUI
import PhotosUI
import CoreLocation

// MARK: - OXION FOOD: кабинет кухни, режим курьера, управление (админ)

struct FoodKitchenView: View {
    let rid: Int
    private struct Resp: Decodable {
        struct R: Decodable { let id: Int; let name: String; let status: String; let address: String?; let city: String? }
        let restaurant: R; let role: String; let date: String; let orders: [FDOrder]
    }
    private struct Dishes: Decodable { let items: [FDDish] }
    private struct Report: Decodable {
        struct T: Decodable { let title: String; let n: Int }
        let month: String; let orders: Int; let delivered: Int; let cancelled: Int; let turnoverKop: Int; let payoutKop: Int; let commissionKop: Int; let commissionBp: Int; let top: [T]
    }
    @State private var tab = 0
    @State private var date = Date()
    @State private var data: Resp?
    @State private var dishes: [FDDish] = []
    @State private var report: Report?
    @State private var editing: FDDish?
    @State private var creating = false
    @State private var courierFor: FDOrder?
    @State private var courierName = ""
    @State private var error: String?

    var body: some View {
        VStack(spacing: 0) {
            Picker("", selection: $tab) { Text("Заказы").tag(0); Text("Блюда").tag(1); Text("Отчёт").tag(2) }
                .pickerStyle(.segmented).padding(16)
            if let r = data?.restaurant, r.status != "active" {
                Label(r.status == "pending" ? "Кухня на проверке у OXION — блюда можно добавлять уже сейчас" : "Кухня заблокирована администратором",
                      systemImage: "info.circle").font(.caption).foregroundStyle(.orange).padding(.horizontal, 16)
            }
            switch tab {
            case 0: ordersTab
            case 1: dishesTab
            default: reportTab
            }
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle(data?.restaurant.name ?? "Кухня")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: "\(tab)-\(FD.ymd.string(from: date))") { await load() }
        .sheet(item: $editing) { d in NavigationStack { FoodDishEditor(rid: rid, dish: d) { Task { await load() } } }.preferredColorScheme(.dark) }
        .sheet(isPresented: $creating) { NavigationStack { FoodDishEditor(rid: rid, dish: nil) { Task { await load() } } }.preferredColorScheme(.dark) }
        .alert("Назначить курьера", isPresented: Binding(get: { courierFor != nil }, set: { if !$0 { courierFor = nil } })) {
            TextField("@имя курьера", text: $courierName).textInputAutocapitalization(.never)
            Button("Отмена", role: .cancel) {}
            Button("Назначить") { if let o = courierFor { Task { await assign(o) } } }
        }
    }

    private var ordersTab: some View {
        List {
            Section {
                DatePicker("День", selection: $date, displayedComponents: .date).tint(.lime)
            }
            if let o = data?.orders, o.isEmpty { Text("Заказов на этот день нет").foregroundStyle(.secondary) }
            ForEach(data?.orders ?? []) { o in
                Section {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text(o.num ?? "").font(.headline.monospaced())
                            Spacer()
                            Text(o.slot ?? "").font(.subheadline.bold()).foregroundStyle(Color.lime)
                        }
                        ForEach(o.items) { i in
                            HStack { Text(FD.mealTitle(i.meal)).foregroundStyle(.secondary).frame(width: 70, alignment: .leading); Text(i.title) }.font(.subheadline)
                        }
                        Label(o.statusTitle, systemImage: FD.statusIcon(o.status)).font(.subheadline.weight(.semibold)).foregroundStyle(.orange)
                        if let c = o.courier { Label("Курьер: \(c.name ?? "")", systemImage: "scooter").font(.caption).foregroundStyle(.secondary) }
                        HStack {
                            if let next = nextKitchen(o.status) {
                                Button { Task { await setStatus(o, next.0) } } label: {
                                    Text(next.1).font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 14).padding(.vertical, 9).background(Color.lime, in: Capsule())
                                }
                            }
                            if o.courier == nil && !o.finished {
                                Button { courierName = ""; courierFor = o } label: { Label("Курьер", systemImage: "person.badge.plus").font(.subheadline) }
                            }
                            Spacer()
                            if !o.finished && o.status != "picked" {
                                Menu { Button("Отменить заказ", role: .destructive) { Task { await setStatus(o, "cancelled") } } } label: { Image(systemName: "ellipsis.circle").accessibilityLabel("Ещё") }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await load() }
    }

    private func nextKitchen(_ s: String) -> (String, String)? {
        switch s {
        case "placed": ("accepted", "Принять заказ")
        case "accepted": ("cooking", "Начать готовить")
        case "cooking": ("packing", "Собираем")
        case "packing": ("ready", "Готов к передаче курьеру")
        default: nil
        }
    }

    private var dishesTab: some View {
        List {
            Button { creating = true } label: { Label("Добавить блюдо", systemImage: "plus.circle.fill").foregroundStyle(Color.lime) }
            ForEach(dishes) { d in
                Button { editing = d } label: {
                    HStack(spacing: 12) {
                        RemoteImage(url: API.media(d.photo), icon: "fork.knife").frame(width: 52, height: 52).clipShape(RoundedRectangle(cornerRadius: 12))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(d.title).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                            Text("\(FD.mealTitle(d.meal)) · \(FD.n(d.kcal)) ккал · \(FD.rub(d.priceKop ?? 0))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if d.hidden == true { Text("скрыто").font(.caption).foregroundStyle(.red) }
                        else if d.available == false { Text("нет в наличии").font(.caption).foregroundStyle(.orange) }
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
    }

    private var reportTab: some View {
        List {
            if let r = report {
                Section("Месяц \(r.month)") {
                    row("Заказов", "\(r.orders)"); row("Доставлено", "\(r.delivered)"); row("Отменено", "\(r.cancelled)")
                    row("Оборот (все заказы)", FD.rub(r.turnoverKop))
                    row("Комиссия OXION (\(r.commissionBp / 100)%)", FD.rub(r.commissionKop))
                    row("К выплате кухне", FD.rub(r.payoutKop)).fontWeight(.bold)
                }
                if !r.top.isEmpty { Section("Популярные блюда") { ForEach(r.top, id: \.title) { row($0.title, "\($0.n)") } } }
            } else { ProgressView() }
        }
        .scrollContentBackground(.hidden)
    }

    private func row(_ k: String, _ v: String) -> some View { HStack { Text(k); Spacer(); Text(v).foregroundStyle(.secondary) } }

    private func load() async {
        do {
            switch tab {
            case 0: data = try await API.call("/fd/kitchen/\(rid)", query: ["date": FD.ymd.string(from: date)])
            case 1: dishes = (try await API.call("/fd/kitchen/\(rid)/dishes") as Dishes).items
            default: report = try await API.call("/fd/kitchen/\(rid)/report")
            }
            if data == nil { data = try? await API.call("/fd/kitchen/\(rid)") }
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func setStatus(_ o: FDOrder, _ s: String) async {
        do {
            let _: FDOrderResp2 = try await API.call("/fd/kitchen/\(rid)/orders/\(o.id)/status", method: "POST", body: ["status": s])
            Haptic.success()
            await load()
        } catch { OxAlert.error(error.localizedDescription) }
    }
    private struct FDOrderResp2: Decodable { let order: FDOrder }

    private func assign(_ o: FDOrder) async {
        do { let _: OK = try await API.call("/fd/kitchen/\(rid)/orders/\(o.id)/courier", method: "POST", body: ["username": courierName]); Haptic.success(); await load() }
        catch { OxAlert.error(error.localizedDescription) }
    }
}

struct FoodDishEditor: View {
    let rid: Int
    let dish: FDDish?
    var onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var about = ""
    @State private var meal = "lunch"
    @State private var grams = ""
    @State private var kcal = ""
    @State private var protein = ""
    @State private var fat = ""
    @State private var carbs = ""
    @State private var price = ""
    @State private var ingredients = ""
    @State private var allergens: Set<String> = []
    @State private var tags = ""
    @State private var available = true
    @State private var photo: PhotosPickerItem?
    @State private var photoData: Data?
    @State private var busy = false

    private func d(_ s: String) -> Double? { Double(s.replacingOccurrences(of: ",", with: ".")) }
    private var calc: Double { (d(protein) ?? 0) * 4 + (d(fat) ?? 0) * 9 + (d(carbs) ?? 0) * 4 }

    var body: some View {
        Form {
            Section {
                PhotosPicker(selection: $photo, matching: .images) {
                    ZStack {
                        if let photoData, let ui = UIImage(data: photoData) { Image(uiImage: ui).resizable().scaledToFill() }
                        else { RemoteImage(url: API.media(dish?.photo), icon: "camera.fill") }
                    }
                    .frame(height: 160).frame(maxWidth: .infinity).clipShape(RoundedRectangle(cornerRadius: 16))
                }
                .listRowInsets(EdgeInsets())
            }
            Section("Блюдо") {
                TextField("Название", text: $title)
                TextField("Описание", text: $about, axis: .vertical)
                Picker("Приём пищи", selection: $meal) { ForEach(FD.meals, id: \.0) { Text($0.1).tag($0.0) } }
                TextField("Вес порции, г", text: $grams).keyboardType(.decimalPad)
                TextField("Цена для OXION, ₽", text: $price).keyboardType(.decimalPad)
                Toggle("В наличии", isOn: $available)
            }
            Section {
                TextField("Калории", text: $kcal).keyboardType(.decimalPad)
                TextField("Белки, г", text: $protein).keyboardType(.decimalPad)
                TextField("Жиры, г", text: $fat).keyboardType(.decimalPad)
                TextField("Углеводы, г", text: $carbs).keyboardType(.decimalPad)
            } header: { Text("КБЖУ на порцию") } footer: {
                if calc > 0 { Text("По БЖУ выходит ≈ \(Int(calc)) ккал. Сервер не примет расхождение больше 25%.") }
            }
            Section("Состав") { TextField("Ингредиенты через запятую", text: $ingredients, axis: .vertical) }
            Section("Аллергены") {
                FlowLayoutSimple(spacing: 6) {
                    ForEach(FD.allergens, id: \.0) { a in
                        let on = allergens.contains(a.0)
                        Button { if on { allergens.remove(a.0) } else { allergens.insert(a.0) } } label: {
                            Text(a.1).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                                .foregroundStyle(on ? Color.black : .primary).background(on ? Color.orange : FD.surface, in: Capsule())
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            Section("Тип питания") { TextField("Теги: веган, без сахара, high-protein", text: $tags) }
            if dish != nil {
                Section { Button("Убрать из меню", role: .destructive) { Task { await remove() } } }
            }
        }
        .tint(.lime)
        .navigationTitle(dish == nil ? "Новое блюдо" : "Блюдо")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { Task { await save() } }.disabled(busy || title.count < 2) }
        }
        .onAppear {
            guard let x = dish else { return }
            title = x.title; about = x.about ?? ""; meal = x.meal ?? "lunch"
            grams = x.grams.map { "\(Int($0))" } ?? ""; kcal = x.kcal.map { "\(Int($0))" } ?? ""
            protein = x.protein.map { "\($0)" } ?? ""; fat = x.fat.map { "\($0)" } ?? ""; carbs = x.carbs.map { "\($0)" } ?? ""
            price = x.priceKop.map { "\($0 / 100)" } ?? ""; ingredients = x.ingredients ?? ""
            allergens = Set(x.allergens ?? []); tags = (x.tags ?? []).joined(separator: ", "); available = x.available ?? true
        }
        .onChange(of: photo) { Task { photoData = try? await photo?.loadTransferable(type: Data.self) } }
    }

    private struct IdResp: Decodable { let id: Int }

    private func save() async {
        busy = true
        defer { busy = false }
        let b: [String: Any] = ["title": title, "about": about, "meal": meal, "grams": d(grams) ?? 0, "kcal": d(kcal) ?? -1, "protein": d(protein) ?? -1,
                                "fat": d(fat) ?? -1, "carbs": d(carbs) ?? -1, "price_kop": Int((d(price) ?? 0) * 100), "ingredients": ingredients,
                                "allergens": Array(allergens), "tags": tags.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }, "available": available]
        do {
            let r: IdResp = dish == nil
                ? try await API.call("/fd/kitchen/\(rid)/dishes", method: "POST", body: b)
                : try await API.call("/fd/kitchen/\(rid)/dishes/\(dish!.id)", method: "PATCH", body: b)
            if let data = photoData, let ui = UIImage(data: data), let jpg = ui.jpegData(compressionQuality: 0.82) {
                let _: OK = try await API.upload("/fd/kitchen/\(rid)/dishes/\(r.id)/photo", data: jpg)
            }
            Haptic.success()
            onSave()
            dismiss()
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func remove() async {
        guard let x = dish else { return }
        let _: OK? = try? await API.call("/fd/kitchen/\(rid)/dishes/\(x.id)", method: "DELETE")
        onSave(); dismiss()
    }
}

struct FoodKitchenApplyView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var city = ""
    @State private var address = ""
    @State private var contact = ""
    @State private var about = ""
    @State private var busy = false
    var body: some View {
        Form {
            Section {
                TextField("Название кухни или ресторана", text: $name)
                TextField("Город", text: $city)
                TextField("Адрес кухни", text: $address)
                TextField("Телефон или Telegram", text: $contact)
                TextField("О кухне: что готовите, сколько порций в день", text: $about, axis: .vertical).lineLimit(3...8)
            } footer: { Text("После заявки у вас появится кабинет кухни: добавляйте блюда с КБЖУ и фото. Заказы начнут приходить, когда OXION проверит кухню.") }
            Section { Button(busy ? "Отправляю…" : "Отправить заявку") { Task { await send() } }.disabled(name.count < 2 || contact.count < 3 || busy) }
        }
        .tint(.lime)
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Подключить кухню")
    }
    private func send() async {
        busy = true
        defer { busy = false }
        do {
            let _: OK = try await API.call("/fd/kitchen/apply", method: "POST", body: ["name": name, "city": city, "address": address, "contact": contact, "about": about])
            Haptic.success()
            OxAlert.show(icon: "checkmark.seal.fill", title: "Заявка отправлена", message: "Кабинет кухни уже доступен на главной FOOD")
            await FoodStore.shared.load()
            dismiss()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Курьер

@MainActor
final class FoodCourierLocator: NSObject, CLLocationManagerDelegate {
    static let shared = FoodCourierLocator()
    private let lm = CLLocationManager()
    var orderIds: [Int] = []
    private var last: Date = .distantPast
    var onAuth: ((Bool) -> Void)?

    override init() {
        super.init()
        lm.delegate = self
        lm.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        lm.distanceFilter = 25
    }
    func start() { lm.requestWhenInUseAuthorization(); lm.startUpdatingLocation() }
    func stop() { lm.stopUpdatingLocation() }

    nonisolated func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        guard let l = locations.last else { return }
        Task { @MainActor in
            // не чаще раза в 10 секунд — бережём батарею и сервер
            guard Date().timeIntervalSince(self.last) > 10 else { return }
            self.last = Date()
            for id in self.orderIds {
                let _: OK? = try? await API.call("/fd/courier/\(id)/loc", method: "POST", body: ["lat": l.coordinate.latitude, "lon": l.coordinate.longitude])
            }
        }
    }
    nonisolated func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        let ok = manager.authorizationStatus == .authorizedWhenInUse || manager.authorizationStatus == .authorizedAlways
        Task { @MainActor in self.onAuth?(ok) }
    }
}

struct FoodCourierView: View {
    private struct Resp: Decodable { let mine: [FDOrder]; let free: [FDOrder] }
    @State private var data: Resp?
    @State private var sharing = false
    @State private var denied = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        List {
            Section {
                Toggle(isOn: $sharing) {
                    VStack(alignment: .leading) {
                        Text("Передавать геопозицию")
                        Text("Только пока экран открыт и у вас есть заказы в пути. Клиент видит вас на карте.").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(.lime)
                if denied { Text("Разрешите геопозицию для OXION в Настройках iPhone").font(.caption).foregroundStyle(.orange) }
            }
            Section("Мои доставки") {
                if data?.mine.isEmpty ?? true { Text("Нет активных доставок").foregroundStyle(.secondary) }
                ForEach(data?.mine ?? []) { o in courierRow(o, mine: true) }
            }
            Section("Свободные заказы") {
                if data?.free.isEmpty ?? true { Text("Пока нет готовых заказов").foregroundStyle(.secondary) }
                ForEach(data?.free ?? []) { o in courierRow(o, mine: false) }
            }
        }
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Курьер")
        .refreshable { await load() }
        .task {
            FoodCourierLocator.shared.onAuth = { ok in denied = !ok && sharing }
            while !Task.isCancelled { await load(); try? await Task.sleep(for: .seconds(20)) }
        }
        .onChange(of: sharing) { if sharing { FoodCourierLocator.shared.start() } else { FoodCourierLocator.shared.stop() } }
        .onDisappear { FoodCourierLocator.shared.stop() }
    }

    private func courierRow(_ o: FDOrder, mine: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(o.restaurant?.name ?? "Кухня").font(.headline)
                Spacer()
                Text(o.slot ?? "").font(.subheadline.bold()).foregroundStyle(Color.lime)
            }
            if let a = o.address {
                Button {
                    var q = URLComponents(string: "http://maps.apple.com/")!
                    q.queryItems = a.lat != nil ? [URLQueryItem(name: "daddr", value: "\(a.lat!),\(a.lon!)")] : [URLQueryItem(name: "daddr", value: a.address)]
                    if let u = q.url { openURL(u) }
                } label: { Label(a.short, systemImage: "mappin.and.ellipse").font(.subheadline) }
                let extra = [a.entrance.map { "подъезд \($0)" }, a.floor.map { "этаж \($0)" }, a.comment].compactMap { $0 }.filter { !$0.isEmpty }
                if !extra.isEmpty { Text(extra.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary) }
            }
            Text(o.statusTitle).font(.caption.weight(.semibold)).foregroundStyle(.orange)
            HStack {
                if !mine {
                    btn("Взять заказ") { Task { await post("/fd/courier/\(o.id)/take", [:]) } }
                } else if let n = next(o.status) {
                    btn(n.1) { Task { await post("/fd/courier/\(o.id)/status", ["status": n.0]) } }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func btn(_ t: String, _ a: @escaping () -> Void) -> some View {
        Button(action: a) { Text(t).font(.subheadline.bold()).foregroundStyle(.black).padding(.horizontal, 16).padding(.vertical, 9).background(Color.lime, in: Capsule()) }
    }

    private func next(_ s: String) -> (String, String)? {
        switch s {
        case "ready", "packing": ("picked", "Забрал заказ")
        case "picked": ("on_way", "Еду к клиенту")
        case "on_way": ("near", "Я рядом")
        case "near": ("delivered", "Доставлено")
        default: nil
        }
    }

    private func load() async {
        if let r: Resp = try? await API.call("/fd/courier") {
            withAnimation { data = r }
            FoodCourierLocator.shared.orderIds = r.mine.filter { $0.onTheWay }.map(\.id)
        }
    }
    private func post(_ path: String, _ b: [String: Any]) async {
        do {
            struct Any_: Decodable {}
            let _: Any_ = try await API.call(path, method: "POST", body: b)
            Haptic.success()
            await load()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Управление OXION FOOD (администратор)

struct FoodAdminView: View {
    private struct Dash: Decodable {
        struct T: Decodable { let title: String; let n: Int }
        struct P: Decodable, Identifiable { let id: Int; let num: String?; let date: String; let slot: String?; let status: String; let statusTitle: String? }
        let activeSubs: Int; let revenueKop: Int; let payments: Int; let gmvKop: Int; let platformKop: Int; let commissionBp: Int
        let orders: Int; let delivered: Int; let avgCheckKop: Int; let popularDishes: [T]; let popularPlans: [T]; let newClients: Int
        let renewalRate: Int?; let conversion: Double?; let problemOrders: [P]; let paymentsOn: Bool; let livePushOn: Bool
    }
    @State private var dash: Dash?
    @State private var section = 0

    var body: some View {
        List {
            Picker("", selection: $section) {
                Text("Обзор").tag(0); Text("Тарифы").tag(1); Text("Кухни").tag(2); Text("Заказы").tag(3); Text("Ещё").tag(4)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            switch section {
            case 0: overview
            case 1: FoodAdminPlans()
            case 2: FoodAdminRestaurants()
            case 3: FoodAdminOrders()
            default: FoodAdminMore()
            }
        }
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("OXION FOOD")
        .task { dash = try? await API.call("/fd/admin/dashboard") }
        .refreshable { dash = try? await API.call("/fd/admin/dashboard") }
    }

    @ViewBuilder private var overview: some View {
        if let d = dash {
            if !d.paymentsOn || !d.livePushOn {
                Section("Нужно настроить") {
                    if !d.paymentsOn { Label("ЮKassa: YK_SHOP_ID и YK_SECRET_KEY в Cloudflare", systemImage: "creditcard.trianglebadge.exclamationmark").foregroundStyle(.orange) }
                    if !d.livePushOn { Label("APNs-ключ для обновления Live Activity в фоне", systemImage: "bell.badge.slash").foregroundStyle(.orange) }
                }
            }
            Section("30 дней") {
                row("Активные подписки", "\(d.activeSubs)")
                row("Выручка (оплаты подписок)", FD.rub(d.revenueKop))
                row("Оборот кухонь (GMV)", FD.rub(d.gmvKop))
                row("Доход OXION (комиссия \(d.commissionBp / 100)%)", FD.rub(d.platformKop))
                row("Средний чек", FD.rub(d.avgCheckKop))
                row("Заказы / доставлено", "\(d.orders) / \(d.delivered)")
                row("Новые клиенты", "\(d.newClients)")
                row("Продление", d.renewalRate.map { "\($0)%" } ?? "—")
                row("Конверсия просмотр → оплата", d.conversion.map { String(format: "%.1f%%", $0) } ?? "—")
            }
            if !d.popularDishes.isEmpty { Section("Популярные блюда") { ForEach(d.popularDishes, id: \.title) { row($0.title, "\($0.n)") } } }
            if !d.popularPlans.isEmpty { Section("Тарифы") { ForEach(d.popularPlans, id: \.title) { row($0.title, "\($0.n)") } } }
            Section("Проблемные доставки") {
                if d.problemOrders.isEmpty { Text("Опозданий нет").foregroundStyle(.secondary) }
                ForEach(d.problemOrders) { o in
                    NavigationLink(value: FoodDest.track(o.id)) { row("\(o.num ?? "") · \(o.slot ?? "")", o.statusTitle ?? o.status) }
                }
            }
        } else { ProgressView() }
    }

    private func row(_ k: String, _ v: String) -> some View { HStack { Text(k); Spacer(); Text(v).foregroundStyle(.secondary) } }
}

struct FoodAdminPlans: View {
    private struct Resp: Decodable { let items: [FDPlan] }
    @State private var items: [FDPlan] = []
    @State private var edit: FDPlan?
    @State private var creating = false
    var body: some View {
        Section {
            ForEach(items) { p in
                Button { edit = p } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text(p.title).font(.headline).foregroundStyle(.primary)
                            Text("\(p.mealsPerDay) блюд/день · \(p.days) дней").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(FD.rub(p.priceKop)).foregroundStyle(p.active == false ? .secondary : Color.lime)
                    }
                }
            }
            Button("Новый тариф") { creating = true }
        } footer: { Text("Цены и условия тарифов хранятся на сервере — в приложении ничего не зашито.") }
        .task { await load() }
        .sheet(item: $edit) { p in NavigationStack { PlanForm(plan: p) { Task { await load() } } }.preferredColorScheme(.dark) }
        .sheet(isPresented: $creating) { NavigationStack { PlanForm(plan: nil) { Task { await load() } } }.preferredColorScheme(.dark) }
    }
    private func load() async { if let r: Resp = try? await API.call("/fd/admin/plans") { items = r.items } }

    struct PlanForm: View {
        let plan: FDPlan?
        var onSave: () -> Void
        @Environment(\.dismiss) private var dismiss
        @State private var code = ""
        @State private var title = ""
        @State private var price = ""
        @State private var days = "30"
        @State private var meals = 2
        @State private var features = ""
        @State private var canSwap = true
        @State private var custom = false
        @State private var active = true
        @State private var sort = "0"
        var body: some View {
            Form {
                if plan == nil { TextField("Код (FIT)", text: $code).textInputAutocapitalization(.characters) }
                TextField("Название", text: $title)
                TextField("Цена, ₽", text: $price).keyboardType(.numberPad)
                TextField("Дней", text: $days).keyboardType(.numberPad)
                Stepper("Блюд в день: \(meals)", value: $meals, in: 1...3)
                TextField("Возможности (каждая с новой строки)", text: $features, axis: .vertical).lineLimit(3...8)
                Toggle("Можно менять блюда", isOn: $canSwap)
                Toggle("Индивидуальные параметры", isOn: $custom)
                Toggle("Продаётся", isOn: $active)
                TextField("Порядок", text: $sort).keyboardType(.numberPad)
            }
            .tint(.lime)
            .navigationTitle(plan?.title ?? "Новый тариф")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { Task { await save() } } } }
            .onAppear {
                guard let p = plan else { return }
                title = p.title; price = "\(p.priceKop / 100)"; days = "\(p.days)"; meals = p.mealsPerDay; features = p.features.joined(separator: "\n")
                canSwap = p.canSwap; custom = p.custom; active = p.active ?? true; sort = "\(p.sort ?? 0)"
            }
        }
        private func save() async {
            let b: [String: Any] = ["code": code, "title": title, "price_kop": (Int(price) ?? 0) * 100, "days": Int(days) ?? 30, "meals_per_day": meals,
                                    "features": features.split(separator: "\n").map(String.init), "can_swap": canSwap, "custom": custom, "active": active, "sort": Int(sort) ?? 0]
            do {
                let _: OK = plan == nil ? try await API.call("/fd/admin/plans", method: "POST", body: b)
                                        : try await API.call("/fd/admin/plans/\(plan!.id)", method: "PATCH", body: b)
                onSave(); dismiss()
            } catch { OxAlert.error(error.localizedDescription) }
        }
    }
}

private struct FoodAdminRestaurants: View {
    private struct R: Decodable, Identifiable { let id: Int; let name: String; let status: String; let city: String?; let contact: String?; let dishes: Int? }
    private struct Resp: Decodable { let items: [R] }
    @State private var items: [R] = []
    @State private var staffFor: R?
    @State private var username = ""
    var body: some View {
        Section {
            if items.isEmpty { Text("Кухонь пока нет").foregroundStyle(.secondary) }
            ForEach(items) { r in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(r.name).font(.headline)
                        Spacer()
                        Text(r.status == "active" ? "работает" : r.status == "pending" ? "заявка" : "заблокирована").font(.caption.bold())
                            .foregroundStyle(r.status == "active" ? Color.lime : r.status == "pending" ? .orange : .red)
                    }
                    Text([r.city, r.contact, "\(r.dishes ?? 0) блюд"].compactMap { $0 }.joined(separator: " · ")).font(.caption).foregroundStyle(.secondary)
                    HStack(spacing: 14) {
                        if r.status != "active" { Button("Одобрить") { Task { await act(r, r.status == "blocked" ? "unblock" : "approve") } }.foregroundStyle(Color.lime) }
                        if r.status == "active" { Button("Заблокировать") { Task { await act(r, "block") } }.foregroundStyle(.red) }
                        Button("Сотрудник") { username = ""; staffFor = r }
                        NavigationLink(value: FoodDest.kitchen(r.id)) { Text("Кабинет") }
                    }
                    .font(.subheadline).buttonStyle(.plain)
                }
            }
        }
        .task { await load() }
        .alert("Добавить сотрудника кухни", isPresented: Binding(get: { staffFor != nil }, set: { if !$0 { staffFor = nil } })) {
            TextField("@имя пользователя", text: $username).textInputAutocapitalization(.never)
            Button("Отмена", role: .cancel) {}
            Button("Добавить") { if let r = staffFor { Task { let _: OK? = try? await API.call("/fd/admin/restaurants/\(r.id)/staff", method: "POST", body: ["username": username, "role": "manager"]); Haptic.success() } } }
        }
    }
    private func load() async { if let r: Resp = try? await API.call("/fd/admin/restaurants") { items = r.items } }
    private func act(_ r: R, _ a: String) async {
        do { let _: OK = try await API.call("/fd/admin/restaurants/\(r.id)/\(a)", method: "POST"); Haptic.success(); await load() }
        catch { OxAlert.error(error.localizedDescription) }
    }
}

private struct FoodAdminOrders: View {
    private struct O: Decodable, Identifiable { let id: Int; let num: String?; let slot: String?; let status: String; let statusTitle: String?; let restaurant: String? }
    private struct Resp: Decodable { let items: [O] }
    @State private var date = Date()
    @State private var items: [O] = []
    @State private var fix: O?
    @State private var newStatus = "delivered"
    @State private var note = ""
    private let statuses = ["placed", "accepted", "cooking", "packing", "ready", "picked", "on_way", "near", "delivered", "cancelled"]
    var body: some View {
        Section {
            DatePicker("День", selection: $date, displayedComponents: .date).tint(.lime)
            if items.isEmpty { Text("Заказов нет").foregroundStyle(.secondary) }
            ForEach(items) { o in
                HStack {
                    NavigationLink(value: FoodDest.track(o.id)) {
                        VStack(alignment: .leading) {
                            Text("\(o.num ?? "") · \(o.slot ?? "")").font(.subheadline.weight(.semibold))
                            Text("\(o.restaurant ?? "") · \(o.statusTitle ?? o.status)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Button { fix = o; note = ""; newStatus = o.status } label: { Image(systemName: "wrench.and.screwdriver").accessibilityLabel("Настройки") }.buttonStyle(.plain)
                }
            }
        } footer: { Text("Ручная правка статуса пишется в журнал с причиной и автором.") }
        .task(id: FD.ymd.string(from: date)) { await load() }
        .sheet(item: $fix) { o in
            NavigationStack {
                Form {
                    Picker("Статус", selection: $newStatus) { ForEach(statuses, id: \.self) { Text($0).tag($0) } }
                    TextField("Причина (обязательно)", text: $note)
                }
                .navigationTitle(o.num ?? "Заказ")
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Исправить") { Task { await apply(o) } }.disabled(note.count < 3) } }
            }
            .preferredColorScheme(.dark)
            .presentationDetents([.medium])
        }
    }
    private func load() async { if let r: Resp = try? await API.call("/fd/admin/orders", query: ["date": FD.ymd.string(from: date)]) { items = r.items } }
    private func apply(_ o: O) async {
        do { let _: OK = try await API.call("/fd/admin/orders/\(o.id)/status", method: "POST", body: ["status": newStatus, "note": note]); fix = nil; await load() }
        catch { OxAlert.error(error.localizedDescription) }
    }
}

private struct FoodAdminMore: View {
    private struct S: Decodable, Identifiable { let id: Int; let user: String; let plan: String; let status: String; let statusTitle: String?; let priceKop: Int }
    private struct SR: Decodable { let items: [S] }
    private struct C: Decodable, Identifiable { let id: Int; let name: String?; let phone: String?; let active: Bool }
    private struct CR: Decodable { let items: [C] }
    private struct Pr: Decodable, Identifiable { var id: String { code }; let code: String; let percent: Int; let usesLeft: Int?; let until: String? }
    private struct PR: Decodable { let items: [Pr] }
    private struct Set_: Decodable { let commissionBp: Int }
    @State private var subs: [S] = []
    @State private var couriers: [C] = []
    @State private var promos: [Pr] = []
    @State private var commission = 15.0
    @State private var courierName = ""
    @State private var courierPhone = ""
    @State private var promoCode = ""
    @State private var promoPct = 10.0
    @State private var activateFor: S?
    @State private var note = ""

    var body: some View {
        Group {
            Section("Курьеры") {
                ForEach(couriers) { c in HStack { Text(c.name ?? "—"); Spacer(); Text(c.phone ?? "").foregroundStyle(.secondary) } }
                TextField("@имя курьера", text: $courierName).textInputAutocapitalization(.never)
                TextField("Телефон для клиентов", text: $courierPhone).keyboardType(.phonePad)
                Button("Добавить курьера") { Task { let _: OK? = try? await API.call("/fd/admin/couriers", method: "POST", body: ["username": courierName, "phone": courierPhone]); courierName = ""; await load() } }
                    .disabled(courierName.isEmpty)
            }
            Section {
                ForEach(subs) { s in
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(s.user) · \(s.plan)").font(.subheadline)
                            Text("\(s.statusTitle ?? s.status) · \(FD.rub(s.priceKop))").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if s.status == "pending_payment" { Button("Активировать") { note = ""; activateFor = s }.font(.caption.bold()).buttonStyle(.plain).foregroundStyle(Color.lime) }
                    }
                }
            } header: { Text("Подписки") } footer: { Text("«Активировать» — только если оплата получена вне приложения. Причина попадёт в журнал.") }
            Section("Промокоды") {
                ForEach(promos) { p in HStack { Text(p.code).monospaced(); Spacer(); Text("−\(p.percent)%").foregroundStyle(Color.lime) } }
                TextField("КОД", text: $promoCode).textInputAutocapitalization(.characters)
                Stepper("Скидка \(Int(promoPct))%", value: $promoPct, in: 1...90)
                Button("Создать промокод") { Task { let _: PR? = try? await API.call("/fd/admin/promos", method: "POST", body: ["code": promoCode, "percent": Int(promoPct)]); promoCode = ""; await load() } }
                    .disabled(promoCode.count < 3)
            }
            Section("Комиссия OXION с кухонь") {
                Stepper("\(Int(commission))%", value: $commission, in: 0...50)
                Button("Сохранить") { Task { let _: Set_? = try? await API.call("/fd/admin/settings", method: "PUT", body: ["commission_bp": Int(commission * 100)]); Haptic.success() } }
            }
            Section {
                Button("Сформировать заказы сейчас") { Task { let _: OK? = try? await API.call("/fd/admin/sweep", method: "POST"); Haptic.success() } }
            } footer: { Text("Обычно это делает cron Cloudflare каждые несколько минут.") }
        }
        .task { await load() }
        .alert("Активировать вручную", isPresented: Binding(get: { activateFor != nil }, set: { if !$0 { activateFor = nil } })) {
            TextField("Как получена оплата", text: $note)
            Button("Отмена", role: .cancel) {}
            Button("Активировать") { if let s = activateFor { Task { do { let _: OK = try await API.call("/fd/admin/subs/\(s.id)/activate", method: "POST", body: ["note": note]); await load() } catch { OxAlert.error(error.localizedDescription) } } } }
        }
    }
    private func load() async {
        if let r: SR = try? await API.call("/fd/admin/subs") { subs = r.items }
        if let r: CR = try? await API.call("/fd/admin/couriers") { couriers = r.items }
        if let r: PR = try? await API.call("/fd/admin/promos") { promos = r.items }
        if let r: Set_ = try? await API.call("/fd/admin/settings") { commission = Double(r.commissionBp) / 100 }
    }
}
