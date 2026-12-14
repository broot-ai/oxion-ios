import SwiftUI
import CoreLocation

// MARK: - OXION FOOD: оформление подписки, профиль питания, управление подпиской

struct FoodCheckoutView: View {
    var onDone: () -> Void
    private struct Plans: Decodable { let items: [FDPlan]; let provider: String? }
    private struct SubResp: Decodable { let sub: FDSub }
    private struct PayResp: Decodable { let status: String; let confirmationUrl: String?; let paymentId: String? }

    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase
    @State private var step = 0
    @State private var plans: [FDPlan] = []
    @State private var provider: String?
    @State private var plan: FDPlan?
    @State private var periods = 1
    @State private var hasProfile = false
    @State private var addresses: [FDAddress] = []
    @State private var address: FDAddress?
    @State private var addingAddress = false
    @State private var weekdays: Set<Int> = [1, 2, 3, 4, 5]
    @State private var slot = "12:00-14:00"
    @State private var starts = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
    @State private var terms = false
    @State private var autoRenew = false
    @State private var promo = ""
    @State private var busy = false
    @State private var sub: FDSub?
    @State private var waitingPay = false
    @State private var profileOpen = false

    private let titles = ["Тариф", "Срок", "Профиль", "Адрес", "Расписание", "Старт", "Условия"]
    private var total: Int { (plan?.priceKop ?? 0) * periods }

    var body: some View {
        VStack(spacing: 0) {
            progress
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    Text(titles[min(step, titles.count - 1)]).font(.largeTitle.bold()).padding(.top, 6)
                    Group {
                        switch step {
                        case 0: planStep
                        case 1: periodStep
                        case 2: profileStep
                        case 3: addressStep
                        case 4: scheduleStep
                        case 5: startStep
                        default: termsStep
                        }
                    }
                    .transition(.asymmetric(insertion: .move(edge: .trailing).combined(with: .opacity), removal: .move(edge: .leading).combined(with: .opacity)))
                }
                .padding(16)
            }
            footer
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Подписка")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $addingAddress) {
            NavigationStack { FoodAddressForm { a in addresses.insert(a, at: 0); address = a } }.preferredColorScheme(.dark)
        }
        .sheet(isPresented: $profileOpen, onDismiss: { Task { await checkProfile() } }) {
            NavigationStack { FoodProfileView() }.preferredColorScheme(.dark)
        }
        // вернулись из оплаты — сервер сам спрашивает ЮKassa
        .onChange(of: phase) { if phase == .active && waitingPay { Task { await checkPaid() } } }
    }

    private var progress: some View {
        HStack(spacing: 4) {
            ForEach(0..<titles.count, id: \.self) { i in
                Capsule().fill(i <= step ? Color.lime : Color.white.opacity(0.12)).frame(height: 4)
            }
        }
        .padding(.horizontal, 16).padding(.top, 8)
        .animation(.spring(duration: 0.4), value: step)
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if plan != nil {
                HStack {
                    Text("Итого").foregroundStyle(.secondary)
                    Spacer()
                    Text(FD.rub(total)).font(.title3.bold()).contentTransition(.numericText()).animation(.snappy, value: total)
                }
            }
            HStack(spacing: 10) {
                if step > 0 {
                    Button { Haptic.tap(.light); withAnimation(.spring(duration: 0.4)) { step -= 1 } } label: {
                        Image(systemName: "chevron.left").accessibilityLabel("Назад").font(.headline).frame(width: 54, height: 54).background(FD.surface, in: Circle())
                    }
                    .buttonStyle(.plain)
                }
                if step < titles.count - 1 {
                    FDPrimaryButton(title: "Далее", icon: "arrow.right") { next() }
                        .opacity(canNext ? 1 : 0.4).disabled(!canNext)
                } else {
                    FDPrimaryButton(title: provider == nil ? "Оформить" : "Оплатить \(FD.rub(total))", icon: "creditcard.fill", busy: busy) { Task { await pay() } }
                        .opacity(terms ? 1 : 0.4).disabled(!terms)
                }
            }
        }
        .padding(16)
        .background(.ultraThinMaterial)
    }

    private var canNext: Bool {
        switch step {
        case 0: plan != nil
        case 2: hasProfile
        case 3: address != nil
        case 4: !weekdays.isEmpty
        default: true
        }
    }
    private func next() { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { step += 1 } }

    // 1. тариф
    private var planStep: some View {
        VStack(spacing: 12) {
            ForEach(plans) { p in
                let on = plan?.id == p.id
                Button { Haptic.tap(.medium); withAnimation(.spring(duration: 0.4, bounce: 0.3)) { plan = p } } label: {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text(p.title).font(.system(size: 26, weight: .black))
                            Spacer()
                            VStack(alignment: .trailing, spacing: 0) {
                                Text(FD.rub(p.priceKop)).font(.title3.bold())
                                Text("за \(p.days) \(RU.plural(p.days, "день", "дня", "дней"))").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        ForEach(p.features, id: \.self) { f in
                            Label(f, systemImage: "checkmark").font(.subheadline).foregroundStyle(on ? .primary : .secondary)
                        }
                        Text("≈ \(FD.rub(p.priceKop / max(1, p.meals))) за блюдо").font(.caption).foregroundStyle(.tertiary)
                    }
                    .padding(18)
                    .background(on ? Color.lime.opacity(0.12) : FD.surface, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).stroke(on ? Color.lime : FD.stroke, lineWidth: on ? 2 : 1))
                    .scaleEffect(on ? 1.0 : 0.98)
                }
                .buttonStyle(.plain)
            }
            if plans.isEmpty { ProgressView().padding(.top, 40) }
        }
    }

    // 2. срок
    private var periodStep: some View {
        VStack(spacing: 10) {
            ForEach([1, 2, 3], id: \.self) { n in
                let days = (plan?.days ?? 30) * n
                Button { Haptic.tap(.light); withAnimation(.snappy) { periods = n } } label: {
                    HStack {
                        VStack(alignment: .leading) {
                            Text("\(days) \(RU.plural(days, "день", "дня", "дней"))").font(.headline)
                            Text("\((plan?.meals ?? 0) * n) блюд").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(FD.rub((plan?.priceKop ?? 0) * n)).font(.headline)
                        Image(systemName: periods == n ? "checkmark.circle.fill" : "circle").foregroundStyle(periods == n ? Color.lime : .secondary)
                    }
                    .padding(16)
                    .background(FD.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
            }
        }
    }

    // 3. профиль питания
    private var profileStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("По профилю мы рассчитаем калории и КБЖУ и не поставим в меню блюда с вашими аллергенами.")
                .font(.subheadline).foregroundStyle(.secondary)
            FDCard {
                HStack {
                    Image(systemName: hasProfile ? "checkmark.seal.fill" : "person.text.rectangle").font(.title2).foregroundStyle(hasProfile ? Color.lime : .secondary)
                    Text(hasProfile ? "Профиль заполнен" : "Профиль не заполнен").font(.headline)
                    Spacer()
                    Button(hasProfile ? "Изменить" : "Заполнить") { profileOpen = true }.buttonStyle(.borderedProminent).tint(.lime).foregroundStyle(.black)
                }
            }
        }
    }

    // 4. адрес
    private var addressStep: some View {
        VStack(spacing: 10) {
            ForEach(addresses) { a in
                Button { Haptic.tap(.light); address = a } label: {
                    HStack {
                        Image(systemName: "mappin.circle.fill").font(.title2).foregroundStyle(address?.id == a.id ? Color.lime : .secondary)
                        VStack(alignment: .leading) {
                            Text(a.label ?? "Адрес").font(.headline)
                            Text(a.short).font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if address?.id == a.id { Image(systemName: "checkmark").foregroundStyle(Color.lime) }
                    }
                    .padding(14)
                    .background(FD.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
                .buttonStyle(.plain)
            }
            Button { addingAddress = true } label: {
                Label("Новый адрес", systemImage: "plus").frame(maxWidth: .infinity).padding(14)
                    .background(FD.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .buttonStyle(.plain)
        }
    }

    // 5. расписание
    private var scheduleStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Дни доставки").font(.headline)
            HStack(spacing: 6) {
                ForEach(1...7, id: \.self) { d in
                    let on = weekdays.contains(d)
                    Button { Haptic.tap(.light); if on { weekdays.remove(d) } else { weekdays.insert(d) } } label: {
                        Text(FD.weekdays[d - 1]).font(.subheadline.bold()).frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(on ? Color.black : .primary)
                            .background(on ? Color.lime : FD.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Интервал доставки").font(.headline).padding(.top, 6)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 8) {
                ForEach(FD.slots, id: \.self) { s in
                    Button { Haptic.tap(.light); slot = s } label: {
                        Text(s.replacingOccurrences(of: "-", with: " – ")).font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity).frame(height: 44)
                            .foregroundStyle(slot == s ? Color.black : .primary)
                            .background(slot == s ? Color.lime : FD.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
            Text("Блюда на весь день привозят одной доставкой в выбранный интервал.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // 6. старт
    private var startStep: some View {
        VStack(alignment: .leading, spacing: 10) {
            DatePicker("Начало подписки", selection: $starts, in: Date()...Calendar.current.date(byAdding: .day, value: 60, to: Date())!, displayedComponents: .date)
                .datePickerStyle(.graphical).tint(.lime)
            Text("Первая доставка — в ближайший выбранный день после начала.").font(.caption).foregroundStyle(.secondary)
        }
    }

    // 7. условия
    private var termsStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            FDCard {
                VStack(alignment: .leading, spacing: 8) {
                    row("Тариф", plan?.title ?? "")
                    row("Срок", "\((plan?.days ?? 0) * periods) дней · \((plan?.meals ?? 0) * periods) блюд")
                    row("Доставка", "\(weekdays.sorted().map { FD.weekdays[$0 - 1] }.joined(separator: ", ")) · \(slot)")
                    row("Адрес", address?.short ?? "")
                    row("Начало", starts.formatted(.dateTime.day().month(.wide).locale(Locale(identifier: "ru_RU"))))
                }
            }
            TextField("Промокод", text: $promo).textInputAutocapitalization(.characters)
                .padding(14).background(FD.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            Toggle(isOn: $autoRenew) {
                VStack(alignment: .leading) {
                    Text("Напоминать о продлении")
                    Text("За 3 дня до конца пришлём уведомление. Деньги без вашего подтверждения не списываются.").font(.caption).foregroundStyle(.secondary)
                }
            }
            .tint(.lime)
            Toggle(isOn: $terms) {
                Text("Согласен с условиями: подписка начинает действовать после подтверждения оплаты; меняя тариф, остаток оплаченного периода засчитывается.")
                    .font(.subheadline)
            }
            .tint(.lime)
            if provider == nil {
                Label("Онлайн-оплата ещё не подключена: подписка сохранится как «Ожидает оплаты», активировать её сможет администратор после оплаты.", systemImage: "info.circle")
                    .font(.caption).foregroundStyle(.orange)
            }
            if let s = sub, s.status == "active" {
                Label("Подписка активна!", systemImage: "checkmark.seal.fill").font(.headline).foregroundStyle(Color.lime)
            } else if waitingPay {
                HStack { ProgressView(); Text("Проверяем оплату…").foregroundStyle(.secondary) }
            }
        }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack(alignment: .top) {
            Text(k).foregroundStyle(.secondary).frame(width: 80, alignment: .leading)
            Text(v).fontWeight(.semibold)
        }
        .font(.subheadline)
    }

    private func load() async {
        if let p: Plans = try? await API.call("/fd/plans") {
            plans = p.items; provider = p.provider
            if plan == nil { plan = p.items.first { $0.code == "FIT" } ?? p.items.first }
        }
        struct A: Decodable { let items: [FDAddress] }
        if let a: A = try? await API.call("/fd/addresses") { addresses = a.items; address = address ?? a.items.first }
        await checkProfile()
    }

    private func checkProfile() async {
        struct P: Decodable { let profile: FDProfile? }
        if let p: P = try? await API.call("/fd/profile") { hasProfile = p.profile != nil }
    }

    private func pay() async {
        guard let plan, let address else { return }
        busy = true
        defer { busy = false }
        do {
            var body: [String: Any] = ["plan_id": plan.id, "periods": periods, "address_id": address.id, "slot": slot,
                                       "weekdays": weekdays.sorted(), "starts": FD.ymd.string(from: starts), "terms": true, "auto_renew": autoRenew]
            if !promo.isEmpty { body["promo"] = promo }
            let r: SubResp = try await API.call("/fd/subs", method: "POST", body: body)
            sub = r.sub
            do {
                let p: PayResp = try await API.call("/fd/subs/\(r.sub.id)/pay", method: "POST")
                if p.status == "paid" { await checkPaid(); return }
                if let u = p.confirmationUrl, let url = URL(string: u) {
                    waitingPay = true
                    openURL(url)
                }
            } catch {
                // оплата не подключена — подписка сохранена «ожидает оплаты»
                OxAlert.show(icon: "clock.badge.exclamationmark", tint: .orange, title: "Подписка сохранена", message: error.localizedDescription)
                onDone()
            }
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func checkPaid() async {
        guard let s = sub else { return }
        for _ in 0..<6 {
            struct R: Decodable { let sub: FDSub }
            if let r: R = try? await API.call("/fd/subs/\(s.id)/check", method: "POST") {
                sub = r.sub
                if r.sub.status == "active" {
                    waitingPay = false
                    Haptic.success()
                    OxAlert.show(icon: "checkmark.seal.fill", title: "Подписка оформлена", message: "\(r.sub.plan?.title ?? "") с \(FD.day(r.sub.starts)). Меню на первый день уже готово.")
                    onDone()
                    return
                }
            }
            try? await Task.sleep(for: .seconds(2))
        }
    }
}

// MARK: - Адрес

struct FoodAddressForm: View {
    var onSave: (FDAddress) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var label = "Дом"
    @State private var address = ""
    @State private var entrance = ""
    @State private var floor = ""
    @State private var flat = ""
    @State private var comment = ""
    @State private var busy = false

    var body: some View {
        Form {
            Section {
                Picker("Название", selection: $label) { Text("Дом").tag("Дом"); Text("Работа").tag("Работа"); Text("Зал").tag("Зал") }.pickerStyle(.segmented)
                TextField("Город, улица, дом", text: $address)
            }
            Section {
                TextField("Подъезд", text: $entrance).keyboardType(.numberPad)
                TextField("Этаж", text: $floor).keyboardType(.numberPad)
                TextField("Квартира / офис", text: $flat)
                TextField("Комментарий курьеру", text: $comment, axis: .vertical)
            }
        }
        .tint(.lime)
        .navigationTitle("Адрес доставки")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { Task { await save() } }.disabled(address.count < 5 || busy) }
        }
    }

    private func save() async {
        busy = true
        defer { busy = false }
        // координаты — для карты и расчёта времени прибытия курьера
        var lat: Double?, lon: Double?
        if let p = try? await CLGeocoder().geocodeAddressString(address).first?.location {
            lat = p.coordinate.latitude; lon = p.coordinate.longitude
        }
        var b: [String: Any] = ["label": label, "address": address, "entrance": entrance, "floor": floor, "flat": flat, "comment": comment]
        if let lat, let lon { b["lat"] = lat; b["lon"] = lon }
        do {
            let a: FDAddress = try await API.call("/fd/addresses", method: "POST", body: b)
            if lat == nil { OxAlert.show(icon: "map", tint: .orange, title: "Адрес сохранён", message: "Не удалось найти его на карте — время прибытия будет по интервалу доставки.") }
            onSave(a)
            dismiss()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Профиль питания

struct FoodProfileView: View {
    private struct Resp: Decodable { let profile: FDProfile?; let history: [H]? }
    private struct H: Decodable, Identifiable { var id: Double { at }; let weight: Double?; let goal: String?; let kcal: Double?; let at: Double }
    @Environment(\.dismiss) private var dismiss
    @State private var sex = "m"
    @State private var age = 30.0
    @State private var height = 175.0
    @State private var weight = 75.0
    @State private var target = 70.0
    @State private var activity = "light"
    @State private var trainings = 3.0
    @State private var goal = "keep"
    @State private var allergies: Set<String> = []
    @State private var intolerances: Set<String> = []
    @State private var prefs = ""
    @State private var excluded = ""
    @State private var custom = false
    @State private var kcal = 2000.0
    @State private var protein = 120.0
    @State private var fat = 70.0
    @State private var carbs = 220.0
    @State private var history: [H] = []
    @State private var busy = false

    private var suggested: (Double, Double, Double, Double) {
        let bmr = 10 * weight + 6.25 * height - 5 * age + (sex == "f" ? -161 : 5)
        let act = ["low": 1.2, "light": 1.375, "mid": 1.55, "high": 1.725, "max": 1.9][activity] ?? 1.375
        var k = bmr * act
        if goal == "lose" { k *= 0.82 } else if goal == "gain" { k *= 1.12 } else if goal == "sport" { k *= 1.05 }
        k = (k / 10).rounded() * 10
        let p = (weight * (goal == "gain" || goal == "sport" ? 2 : goal == "lose" ? 1.8 : 1.5)).rounded()
        let f = (weight * (goal == "lose" ? 0.8 : 1)).rounded()
        let c = max(60, ((k - p * 4 - f * 9) / 4).rounded())
        return (k, p, f, c)
    }

    var body: some View {
        Form {
            Section("О вас") {
                Picker("Пол", selection: $sex) { Text("Мужской").tag("m"); Text("Женский").tag("f") }.pickerStyle(.segmented)
                Stepper("Возраст: \(Int(age))", value: $age, in: 12...100)
                Stepper("Рост: \(Int(height)) см", value: $height, in: 120...230)
                Stepper("Вес: \(Int(weight)) кг", value: $weight, in: 35...250)
                Stepper("Целевой вес: \(Int(target)) кг", value: $target, in: 35...250)
            }
            Section("Активность") {
                Picker("Образ жизни", selection: $activity) { ForEach(FD.activity, id: \.0) { Text($0.1).tag($0.0) } }
                Stepper("Тренировок в неделю: \(Int(trainings))", value: $trainings, in: 0...14)
            }
            Section("Цель") {
                ForEach(FD.goals, id: \.0) { g in
                    Button { Haptic.tap(.light); goal = g.0 } label: {
                        HStack {
                            Label(g.1, systemImage: g.2).foregroundStyle(.primary)
                            Spacer()
                            if goal == g.0 { Image(systemName: "checkmark").foregroundStyle(Color.lime) }
                        }
                    }
                }
            }
            Section("Аллергии") { allergenGrid($allergies) }
            Section("Непереносимость") { allergenGrid($intolerances) }
            Section {
                TextField("Предпочтения (через запятую): курица, рыба…", text: $prefs)
                TextField("Не ставить в меню (через запятую): грибы, лук…", text: $excluded)
            } header: { Text("Продукты") }
            Section {
                let s = suggested
                HStack { macro("Ккал", s.0); macro("Б", s.1); macro("Ж", s.2); macro("У", s.3) }
                Toggle("Задать вручную", isOn: $custom)
                if custom {
                    Stepper("Калории: \(Int(kcal))", value: $kcal, in: 1000...5000, step: 50)
                    Stepper("Белки: \(Int(protein)) г", value: $protein, in: 30...350, step: 5)
                    Stepper("Жиры: \(Int(fat)) г", value: $fat, in: 20...250, step: 5)
                    Stepper("Углеводы: \(Int(carbs)) г", value: $carbs, in: 30...700, step: 5)
                }
            } header: { Text("Дневная норма") } footer: {
                Text("Расчёт ориентировочный (формула Миффлина — Сан Жеора) и не является медицинской рекомендацией. При заболеваниях согласуйте рацион с врачом.")
            }
            if !history.isEmpty {
                Section("История изменений") {
                    ForEach(history.prefix(10)) { h in
                        HStack {
                            Text(Date(timeIntervalSince1970: h.at / 1000).formatted(date: .abbreviated, time: .omitted))
                            Spacer()
                            Text("\(Int(h.weight ?? 0)) кг · \(Int(h.kcal ?? 0)) ккал").foregroundStyle(.secondary)
                        }
                        .font(.subheadline)
                    }
                }
            }
        }
        .tint(.lime)
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Профиль питания")
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Сохранить") { Task { await save() } }.disabled(busy) } }
        .task { await load() }
    }

    private func macro(_ t: String, _ v: Double) -> some View {
        VStack { Text("\(Int(v))").font(.headline).contentTransition(.numericText()); Text(t).font(.caption2).foregroundStyle(.secondary) }.frame(maxWidth: .infinity)
    }

    private func allergenGrid(_ set: Binding<Set<String>>) -> some View {
        FlowLayoutSimple(spacing: 6) {
            ForEach(FD.allergens, id: \.0) { a in
                let on = set.wrappedValue.contains(a.0)
                Button { if on { set.wrappedValue.remove(a.0) } else { set.wrappedValue.insert(a.0) } } label: {
                    Text(a.1).font(.caption.weight(.semibold)).padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(on ? Color.black : .primary)
                        .background(on ? Color.orange : FD.surface, in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }

    private func load() async {
        guard let r: Resp = try? await API.call("/fd/profile") else { return }
        history = r.history ?? []
        guard let p = r.profile else { return }
        sex = p.sex ?? "m"; age = p.age ?? age; height = p.height ?? height; weight = p.weight ?? weight; target = p.targetWeight ?? weight
        activity = p.activity ?? activity; trainings = p.trainings ?? 3; goal = p.goal ?? goal
        allergies = Set(p.allergies); intolerances = Set(p.intolerances)
        prefs = p.prefs.joined(separator: ", "); excluded = p.excluded.joined(separator: ", ")
        custom = p.custom ?? false
        kcal = p.kcal ?? kcal; protein = p.protein ?? protein; fat = p.fat ?? fat; carbs = p.carbs ?? carbs
    }

    private func save() async {
        busy = true
        defer { busy = false }
        let split: (String) -> [String] = { $0.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty } }
        var b: [String: Any] = ["sex": sex, "age": age, "height": height, "weight": weight, "target_weight": target, "activity": activity, "trainings": trainings,
                                "goal": goal, "allergies": Array(allergies), "intolerances": Array(intolerances), "prefs": split(prefs), "excluded": split(excluded), "custom": custom]
        if custom { b["kcal"] = kcal; b["protein"] = protein; b["fat"] = fat; b["carbs"] = carbs }
        do {
            let _: Resp = try await API.call("/fd/profile", method: "PUT", body: b)
            Haptic.success()
            await FoodStore.shared.load()
            dismiss()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Управление подпиской

struct FoodSubView: View {
    @Binding var path: [FoodDest]
    private struct SubResp: Decodable { let sub: FDSub }
    private struct PayResp: Decodable { let status: String; let confirmationUrl: String? }
    private struct Quote: Decodable { let creditKop: Int; let costKop: Int; let dueKop: Int; let refundCreditKop: Int; let daysLeft: Int }
    private struct QuoteResp: Decodable { let quote: Quote }
    private struct Plans: Decodable { let items: [FDPlan] }
    @State private var store = FoodStore.shared
    @State private var plans: [FDPlan] = []
    @State private var quote: (FDPlan, Quote)?
    @State private var editSchedule = false
    @State private var weekdays: Set<Int> = []
    @State private var slot = ""
    @State private var addresses: [FDAddress] = []
    @State private var waitingPay = false
    @Environment(\.openURL) private var openURL
    @Environment(\.scenePhase) private var phase

    private var sub: FDSub? { store.home?.sub }

    var body: some View {
        List {
            if let s = sub {
                Section {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Text(s.plan?.title ?? "").font(.system(size: 30, weight: .black))
                            Spacer()
                            Text(s.statusTitle).font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 4)
                                .background(Color.lime.opacity(0.15), in: Capsule()).foregroundStyle(Color.lime)
                        }
                        Text("\(FD.day(s.starts)) — \(FD.day(s.ends))").foregroundStyle(.secondary)
                        HStack(spacing: 24) {
                            stat("\(s.daysLeft)", "дней осталось")
                            stat("\(s.mealsLeft)", "блюд осталось")
                            stat("\(s.mealsUsed)", "получено")
                        }
                        .padding(.top, 6)
                    }
                    .padding(.vertical, 6)
                }
                if s.status == "pending_payment" {
                    Section {
                        Button { Task { await payPending(s) } } label: { Label("Оплатить \(FD.rub(s.priceKop))", systemImage: "creditcard.fill") }
                        Button("Отменить заявку", role: .destructive) { Task { await act(s, "cancel") } }
                    } footer: { Text("Подписка заработает только после подтверждения оплаты сервером.") }
                } else {
                    Section("Управление") {
                        Menu {
                            ForEach([1, 2, 3], id: \.self) { n in Button("\(n * (s.plan?.days ?? 30)) дней — \(FD.rub((s.plan?.priceKop ?? 0) * n))") { Task { await renew(s, n) } } }
                        } label: { Label("Продлить подписку", systemImage: "arrow.clockwise") }
                        if s.status == "active" {
                            Menu {
                                ForEach(plans.filter { $0.id != s.plan?.id }) { p in Button("\(p.title) — \(FD.rub(p.priceKop))") { Task { await askChange(s, p) } } }
                            } label: { Label("Изменить тариф", systemImage: "arrow.up.arrow.down") }
                            Button { Task { await act(s, "pause") } } label: { Label("Поставить на паузу", systemImage: "pause.circle") }
                        }
                        if s.status == "paused" {
                            Button { Task { await act(s, "resume") } } label: { Label("Возобновить", systemImage: "play.circle") }
                        }
                        Button { weekdays = Set(s.weekdays); slot = s.slot ?? FD.slots[3]; editSchedule = true } label: {
                            Label("Расписание: \(s.weekdays.map { FD.weekdays[$0 - 1] }.joined(separator: ", ")) · \(s.slot ?? "")", systemImage: "calendar")
                        }
                        Menu {
                            ForEach(addresses) { a in Button(a.short) { Task { await patch(s, ["address_id": a.id]) } } }
                        } label: { Label(s.address?.short ?? "Адрес доставки", systemImage: "mappin.and.ellipse") }
                        Toggle(isOn: Binding(get: { s.autoRenew }, set: { v in Task { await patch(s, ["auto_renew": v]) } })) {
                            Label("Напоминать о продлении", systemImage: "bell")
                        }
                        .tint(.lime)
                    }
                    if (s.creditKop ?? 0) > 0 {
                        Section { Text("На счёте подписки: \(FD.rub(s.creditKop ?? 0)) — учтём при продлении") }
                    }
                    Section {
                        Button("Отключить продление", role: .destructive) { Task { await act(s, "cancel") } }
                    } footer: { Text("Оплаченный период не обрывается. Для возврата денег напишите в поддержку.") }
                }
            } else {
                Section { Button("Оформить подписку") { path.append(.checkout) } }
            }
        }
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Моя подписка")
        .task {
            if let p: Plans = try? await API.call("/fd/plans") { plans = p.items }
            struct A: Decodable { let items: [FDAddress] }
            if let a: A = try? await API.call("/fd/addresses") { addresses = a.items }
        }
        .onChange(of: phase) { if phase == .active && waitingPay, let s = sub { Task { await check(s) } } }
        .alert("Сменить тариф?", isPresented: Binding(get: { quote != nil }, set: { if !$0 { quote = nil } })) {
            Button("Отмена", role: .cancel) {}
            Button("Сменить тариф") { if let q = quote, let s = sub { Task { await change(s, q.0) } } }
        } message: {
            if let q = quote {
                Text("Остаток текущего тарифа: \(FD.rub(q.1.creditKop)). \(q.0.title) на \(q.1.daysLeft) дн.: \(FD.rub(q.1.costKop)). " +
                     (q.1.dueKop > 0 ? "К оплате: \(FD.rub(q.1.dueKop))." : "Доплата не нужна, \(FD.rub(q.1.refundCreditKop)) останется на счёте подписки."))
            }
        }
        .sheet(isPresented: $editSchedule) {
            NavigationStack {
                Form {
                    Section("Дни") {
                        ForEach(1...7, id: \.self) { d in
                            Toggle(FD.weekdays[d - 1], isOn: Binding(get: { weekdays.contains(d) }, set: { if $0 { weekdays.insert(d) } else { weekdays.remove(d) } }))
                        }
                    }
                    Section("Интервал") { Picker("Интервал", selection: $slot) { ForEach(FD.slots, id: \.self) { Text($0).tag($0) } } }
                }
                .tint(.lime)
                .navigationTitle("Расписание")
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Готово") { if let s = sub { Task { await patch(s, ["weekdays": weekdays.sorted(), "slot": slot]); editSchedule = false } } }
                            .disabled(weekdays.isEmpty)
                    }
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(alignment: .leading) { Text(v).font(.title2.bold()); Text(t).font(.caption).foregroundStyle(.secondary) }
    }

    private func act(_ s: FDSub, _ a: String) async {
        do {
            let _: OKOrSub = try await API.call("/fd/subs/\(s.id)/\(a)", method: "POST")
            Haptic.success()
            await store.load()
        } catch { OxAlert.error(error.localizedDescription) }
    }
    private struct OKOrSub: Decodable { let note: String? }

    private func patch(_ s: FDSub, _ b: [String: Any]) async {
        do { let _: SubResp = try await API.call("/fd/subs/\(s.id)", method: "PATCH", body: b); Haptic.tap(.light); await store.load() }
        catch { OxAlert.error(error.localizedDescription) }
    }

    private func payPending(_ s: FDSub) async {
        do { let p: PayResp = try await API.call("/fd/subs/\(s.id)/pay", method: "POST"); await handlePay(p, s) }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func renew(_ s: FDSub, _ n: Int) async {
        do { let p: PayResp = try await API.call("/fd/subs/\(s.id)/renew", method: "POST", body: ["periods": n]); await handlePay(p, s) }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func askChange(_ s: FDSub, _ p: FDPlan) async {
        do { let q: QuoteResp = try await API.call("/fd/subs/\(s.id)/change", method: "POST", body: ["plan_id": p.id]); quote = (p, q.quote) }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func change(_ s: FDSub, _ p: FDPlan) async {
        do { let r: PayResp = try await API.call("/fd/subs/\(s.id)/change", method: "POST", body: ["plan_id": p.id, "confirm": true]); await handlePay(r, s) }
        catch { OxAlert.error(error.localizedDescription) }
    }
    private func handlePay(_ p: PayResp, _ s: FDSub) async {
        if p.status == "paid" { Haptic.success(); await store.load(); return }
        if let u = p.confirmationUrl, let url = URL(string: u) { waitingPay = true; openURL(url) }
    }
    private func check(_ s: FDSub) async {
        let _: SubResp? = try? await API.call("/fd/subs/\(s.id)/check", method: "POST")
        waitingPay = false
        await store.load()
    }
}
