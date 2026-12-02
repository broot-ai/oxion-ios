import SwiftUI
import MapKit

// MARK: - OXION FOOD: корень раздела, главная, меню на сегодня, каталог, отслеживание

enum FoodDest: Hashable {
    case today(String?)
    case track(Int)
    case sub
    case checkout
    case profile
    case catalog
    case orders
    case kitchen(Int)
    case kitchenApply
    case courier
    case admin
    case notify
}

struct FoodRoot: View {
    var initial: String?
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var phase
    @State private var path: [FoodDest] = []
    @State private var store = FoodStore.shared

    var body: some View {
        NavigationStack(path: $path) {
            FoodHomeView(path: $path)
                .toolbar {
                    ToolbarItem(placement: .topBarLeading) {
                        Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                    }
                }
                .navigationDestination(for: FoodDest.self) { d in
                    switch d {
                    case .today(let date): FoodTodayView(date: date)
                    case .track(let id): FoodTrackView(orderId: id)
                    case .sub: FoodSubView(path: $path)
                    case .checkout: FoodCheckoutView { path.removeAll(); Task { await store.load() } }
                    case .profile: FoodProfileView()
                    case .catalog: FoodCatalogView()
                    case .orders: FoodOrdersView()
                    case .kitchen(let id): FoodKitchenView(rid: id)
                    case .kitchenApply: FoodKitchenApplyView()
                    case .courier: FoodCourierView()
                    case .admin: FoodAdminView()
                    case .notify: FoodNotifyView()
                    }
                }
        }
        .tint(Color.lime)
        .preferredColorScheme(.dark)
        .onAppear { open(initial) }
        .onChange(of: phase) { if phase == .active { Task { await store.load() } } }
    }

    /// food/track/12, food/today/2026-12-03, food/sub, food/kitchen/3, food/courier
    private func open(_ r: String?) {
        guard let r, !r.isEmpty else { return }
        let p = r.split(separator: "/").map(String.init)
        switch p.first {
        case "track": if p.count > 1, let id = Int(p[1]) { path = [.track(id)] }
        case "today": path = [.today(p.count > 1 ? p[1] : nil)]
        case "sub": path = [.sub]
        case "kitchen": if p.count > 1, let id = Int(p[1]) { path = [.kitchen(id)] }
        case "courier": path = [.courier]
        case "checkout": path = [.checkout]
        default: break
        }
    }
}

// MARK: - Главная FOOD

struct FoodHomeView: View {
    @Binding var path: [FoodDest]
    @Environment(AppModel.self) private var model
    @State private var store = FoodStore.shared
    @State private var appeared = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                header
                if let h = store.home {
                    if let s = h.sub, s.status == "active" || s.status == "paused" {
                        if let n = h.next { nextDelivery(n).cardIn(appeared, 1, reduceMotion) }
                        todayCard(h.today).cardIn(appeared, 2, reduceMotion)
                        FoodMacroCard(day: h.today).cardIn(appeared, 3, reduceMotion)
                        subCard(s).cardIn(appeared, 4, reduceMotion)
                    } else if let s = h.sub, s.status == "pending_payment" {
                        pendingCard(s).cardIn(appeared, 1, reduceMotion)
                    } else {
                        promoCard.cardIn(appeared, 1, reduceMotion)
                        if !h.today.eaten.kcal.isZero { FoodMacroCard(day: h.today).cardIn(appeared, 2, reduceMotion) }
                    }
                    links(h).cardIn(appeared, 5, reduceMotion)
                } else if let e = store.error {
                    LoadingOrError(error: e) { Task { await store.load() } }
                } else {
                    ProgressView().padding(.top, 80)
                }
            }
            .padding(16)
            .padding(.bottom, 30)
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await store.load() }
        .task {
            await store.load()
            withAnimation(.spring(duration: 0.6)) { appeared = true }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Avatar(url: API.media(model.me?.photoUrl), name: model.me?.displayName ?? "", size: 48)
            VStack(alignment: .leading, spacing: 2) {
                Text(greeting + ", " + (model.me?.displayName.split(separator: " ").first.map(String.init) ?? "друг"))
                    .font(.title3.bold())
                Text(Date().formatted(.dateTime.weekday(.wide).day().month(.wide).locale(Locale(identifier: "ru_RU"))))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 4) {
                HStack(spacing: 4) {
                    Text("OXION").font(.system(size: 13, weight: .black)).tracking(1.5)
                    Text("FOOD").font(.system(size: 13, weight: .black)).tracking(1.5).foregroundStyle(Color.lime)
                }
                if let s = store.home?.sub {
                    Text(s.statusTitle).font(.caption2.weight(.bold))
                        .padding(.horizontal, 8).padding(.vertical, 3)
                        .background((s.status == "active" ? Color.lime : Color.orange).opacity(0.18), in: Capsule())
                        .foregroundStyle(s.status == "active" ? Color.lime : Color.orange)
                }
                if let n = store.home?.next, n.onTheWay {
                    Label("в пути", systemImage: "scooter").font(.caption2.bold()).foregroundStyle(Color.lime)
                        .symbolEffect(.pulse, isActive: !reduceMotion)
                }
            }
        }
        .padding(.top, 4)
    }

    private var greeting: String {
        let h = Calendar.current.component(.hour, from: Date())
        return h < 5 ? "Доброй ночи" : h < 12 ? "Доброе утро" : h < 18 ? "Добрый день" : "Добрый вечер"
    }

    private var promoCard: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "fork.knife.circle.fill").font(.system(size: 44)).foregroundStyle(Color.lime)
            Text("Готовое питание под вашу цель").font(.title2.bold())
            Text("Кухни-партнёры готовят блюда с точным КБЖУ, курьер привозит в ваш интервал. Калории считаются сами — отметьте блюдо съеденным.")
                .font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 14) {
                feature("chart.pie.fill", "КБЖУ")
                feature("scooter", "Доставка")
                feature("arrow.triangle.2.circlepath", "Замены")
            }
            FDPrimaryButton(title: "Выбрать тариф", icon: "sparkles") { path.append(.checkout) }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            LinearGradient(colors: [Color.lime.opacity(0.22), Color(hex: 0x15170F)], startPoint: .topLeading, endPoint: .bottomTrailing),
            in: RoundedRectangle(cornerRadius: 28, style: .continuous)
        )
        .overlay(RoundedRectangle(cornerRadius: 28, style: .continuous).stroke(Color.lime.opacity(0.25), lineWidth: 1))
    }

    private func feature(_ icon: String, _ t: String) -> some View {
        Label(t, systemImage: icon).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func pendingCard(_ s: FDSub) -> some View {
        FDCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Ожидает оплаты", systemImage: "clock.badge.exclamationmark").font(.headline).foregroundStyle(.orange)
                Text("\(s.plan?.title ?? "") · \(FD.rub(s.priceKop))").font(.title3.bold())
                Text("Подписка сохранена. Оплатите её — и мы составим меню на первый день.").font(.subheadline).foregroundStyle(.secondary)
                FDPrimaryButton(title: "Оплатить", icon: "creditcard.fill") { path.append(.sub) }
            }
        }
    }

    private func nextDelivery(_ n: FDOrder) -> some View {
        Button { path.append(.track(n.id)) } label: {
            FDCard {
                HStack(spacing: 14) {
                    ZStack {
                        Circle().fill(Color.lime.opacity(0.15)).frame(width: 54, height: 54)
                        Image(systemName: FD.statusIcon(n.status)).font(.title2).foregroundStyle(Color.lime)
                            .contentTransition(.symbolEffect(.replace))
                    }
                    VStack(alignment: .leading, spacing: 3) {
                        Text("СЛЕДУЮЩАЯ ДОСТАВКА").font(.caption2.weight(.heavy)).tracking(1).foregroundStyle(.secondary)
                        Text(n.statusTitle).font(.headline).contentTransition(.opacity)
                        Text("\(FD.day(n.date)), \(n.slot ?? "")").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    if n.onTheWay, let eta = n.eta {
                        VStack(spacing: 0) {
                            Text("\(max(0, Int(eta.timeIntervalSinceNow / 60)))").font(.system(size: 30, weight: .bold, design: .rounded)).foregroundStyle(Color.lime)
                                .contentTransition(.numericText())
                            Text("мин").font(.caption).foregroundStyle(.secondary)
                        }
                    } else {
                        Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func todayCard(_ d: FDDay) -> some View {
        Button { path.append(.today(nil)) } label: {
            FDCard {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text("Меню на сегодня").font(.headline)
                        Spacer()
                        Text("\(FD.n(d.planned.kcal)) ккал").font(.subheadline.weight(.semibold)).foregroundStyle(.secondary)
                        Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
                    }
                    if d.meals.isEmpty {
                        Text("Сегодня доставки нет — следующее меню появится накануне").font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(d.meals) { m in
                        HStack(spacing: 12) {
                            RemoteImage(url: API.media(m.dish.photo), icon: "fork.knife")
                                .frame(width: 44, height: 44).clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 1) {
                                Text(m.mealTitle.uppercased()).font(.caption2.weight(.heavy)).foregroundStyle(.secondary)
                                Text(m.dish.title).font(.subheadline.weight(.semibold)).lineLimit(1)
                            }
                            Spacer()
                            FoodMealStatusChip(meal: m)
                        }
                    }
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func subCard(_ s: FDSub) -> some View {
        Button { path.append(.sub) } label: {
            FDCard {
                HStack(spacing: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("МОЯ ПОДПИСКА").font(.caption2.weight(.heavy)).tracking(1).foregroundStyle(.secondary)
                        Text(s.plan?.title ?? "").font(.system(size: 28, weight: .black))
                        Text(s.status == "paused" ? "На паузе" : "до \(FD.day(s.ends))").font(.subheadline).foregroundStyle(.secondary)
                    }
                    Spacer()
                    stat("\(s.daysLeft)", RU.plural(s.daysLeft, "день", "дня", "дней"))
                    stat("\(s.mealsLeft)", RU.plural(s.mealsLeft, "блюдо", "блюда", "блюд"))
                }
            }
        }
        .buttonStyle(.plain)
    }

    private func stat(_ v: String, _ t: String) -> some View {
        VStack(spacing: 0) {
            Text(v).font(.system(size: 24, weight: .bold, design: .rounded)).contentTransition(.numericText())
            Text(t).font(.caption).foregroundStyle(.secondary)
        }
    }

    private func links(_ h: FDHome) -> some View {
        VStack(spacing: 10) {
            HStack(spacing: 10) {
                tile("Каталог блюд", "square.grid.2x2.fill") { path.append(.catalog) }
                tile("История", "clock.arrow.circlepath") { path.append(.orders) }
            }
            HStack(spacing: 10) {
                tile("Профиль питания", "person.text.rectangle.fill") { path.append(.profile) }
                tile("Уведомления", "bell.badge.fill") { path.append(.notify) }
            }
            if h.roles.courier || !h.roles.kitchens.isEmpty || h.roles.admin {
                FDCard(padding: 6) {
                    VStack(spacing: 0) {
                        ForEach(h.roles.kitchens) { k in
                            roleRow("Кабинет кухни · \(k.name)", "frying.pan.fill", k.status == "active" ? nil : (k.status == "pending" ? "на проверке" : "заблокирована")) { path.append(.kitchen(k.id)) }
                        }
                        if h.roles.courier { roleRow("Режим курьера", "scooter", nil) { path.append(.courier) } }
                        if h.roles.admin { roleRow("Управление OXION FOOD", "slider.horizontal.3", nil) { path.append(.admin) } }
                    }
                }
            }
            Button { path.append(.kitchenApply) } label: {
                Text("Вы ресторан или кухня? Подключиться к OXION FOOD").font(.footnote).foregroundStyle(.secondary).underline()
            }
            .padding(.top, 6)
        }
    }

    private func tile(_ t: String, _ icon: String, _ act: @escaping () -> Void) -> some View {
        Button { Haptic.tap(.light); act() } label: {
            HStack(spacing: 10) {
                Image(systemName: icon).foregroundStyle(Color.lime)
                Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.primary).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            .padding(14)
            .background(FD.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
    }

    private func roleRow(_ t: String, _ icon: String, _ note: String?, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 12) {
                Image(systemName: icon).frame(width: 26).foregroundStyle(Color.lime)
                Text(t).font(.subheadline.weight(.semibold)).foregroundStyle(.primary)
                Spacer()
                if let note { Text(note).font(.caption).foregroundStyle(.orange) }
                Image(systemName: "chevron.right").font(.caption).foregroundStyle(.tertiary)
            }
            .padding(12)
        }
        .buttonStyle(.plain)
    }
}

private extension View {
    /// мягкое появление карточек по очереди (с учётом «Уменьшения движения»)
    func cardIn(_ on: Bool, _ i: Int, _ reduce: Bool) -> some View {
        self.opacity(on ? 1 : 0)
            .offset(y: on || reduce ? 0 : 18)
            .animation(reduce ? .none : .spring(duration: 0.55, bounce: 0.15).delay(Double(i) * 0.05), value: on)
    }
}

struct FoodMealStatusChip: View {
    let meal: FDMeal
    var body: some View {
        let (t, c, i): (String, Color, String) = {
            switch meal.status {
            case "eaten": return ("Съедено", .lime, "checkmark.circle.fill")
            case "delivered": return ("Доставлено", Color(hex: 0x5AC8FA), "house.fill")
            case "ordered": return (meal.orderStatusTitle ?? "Заказано", .orange, FD.statusIcon(meal.orderStatus ?? "placed"))
            default: return ("В меню", .secondary, "calendar")
            }
        }()
        Label(t, systemImage: i).font(.caption2.weight(.bold)).foregroundStyle(c).lineLimit(1)
            .padding(.horizontal, 8).padding(.vertical, 4)
            .background(c.opacity(0.14), in: Capsule())
    }
}

// MARK: - Кольца КБЖУ

struct FoodRing: View {
    let value: Double
    let target: Double
    let color: Color
    var line: CGFloat = 10
    @State private var shown = 0.0
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        ZStack {
            Circle().stroke(color.opacity(0.16), lineWidth: line)
            Circle().trim(from: 0, to: shown)
                .stroke(color, style: StrokeStyle(lineWidth: line, lineCap: .round))
                .rotationEffect(.degrees(-90))
        }
        .onAppear { animate() }
        .onChange(of: value) { animate() }
    }
    private func animate() {
        let p = target > 0 ? min(1, value / target) : 0
        if reduceMotion { shown = p } else { withAnimation(.spring(duration: 0.9, bounce: 0.1)) { shown = p } }
    }
}

struct FoodMacroCard: View {
    let day: FDDay
    var body: some View {
        FDCard {
            VStack(alignment: .leading, spacing: 14) {
                HStack {
                    Text("Калории за день").font(.headline)
                    Spacer()
                    let left = max(0, day.target.kcal - day.eaten.kcal)
                    Text("осталось \(FD.n(left)) ккал").font(.subheadline).foregroundStyle(.secondary).contentTransition(.numericText())
                }
                HStack(spacing: 18) {
                    ZStack {
                        FoodRing(value: day.eaten.kcal, target: day.target.kcal, color: .lime, line: 14)
                        VStack(spacing: 0) {
                            Text(FD.n(day.eaten.kcal)).font(.system(size: 26, weight: .bold, design: .rounded)).contentTransition(.numericText())
                            Text("из \(FD.n(day.target.kcal))").font(.caption2).foregroundStyle(.secondary)
                        }
                    }
                    .frame(width: 112, height: 112)
                    VStack(spacing: 12) {
                        macro("Белки", day.eaten.protein, day.target.protein, FD.pColor)
                        macro("Жиры", day.eaten.fat, day.target.fat, FD.fColor)
                        macro("Углеводы", day.eaten.carbs, day.target.carbs, FD.cColor)
                    }
                }
                Text("Цель — ориентир по формуле Миффлина — Сан Жеора, не медицинская рекомендация. Изменить можно в профиле питания.")
                    .font(.caption2).foregroundStyle(.tertiary)
            }
        }
    }
    private func macro(_ t: String, _ v: Double, _ target: Double, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(t).font(.caption.weight(.semibold))
                Spacer()
                Text("\(FD.n(v)) / \(FD.n(target)) г").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(c.opacity(0.16))
                    Capsule().fill(c).frame(width: g.size.width * (target > 0 ? min(1, v / target) : 0))
                        .animation(.spring(duration: 0.8), value: v)
                }
            }
            .frame(height: 6)
        }
    }
}

// MARK: - Меню на сегодня

struct FoodTodayView: View {
    var date: String?
    @State private var day: FDDay?
    @State private var selected: String = FD.ymd.string(from: Date())
    @State private var error: String?
    @State private var swapFor: FDMeal?
    @State private var dishOpen: FDMealDish?
    @State private var store = FoodStore.shared

    private var canSwap: Bool { store.home?.sub?.plan?.canSwap == true }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                dateStrip
                if let d = day {
                    FoodMacroCard(day: d)
                    if d.meals.isEmpty {
                        FDCard { Text("На этот день блюд нет. Меню на завтра формируется накануне, после оплаты подписки — сразу на первый день.").font(.subheadline).foregroundStyle(.secondary) }
                    }
                    ForEach(d.meals) { m in mealCard(m) }
                } else if let error {
                    LoadingOrError(error: error) { Task { await load() } }
                } else { ProgressView().padding(.top, 60) }
            }
            .padding(16)
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Меню")
        .task {
            if let date { selected = date }
            await load()
        }
        .onChange(of: selected) { Task { await load() } }
        .refreshable { await load() }
        .sheet(item: $swapFor) { m in
            NavigationStack {
                FoodCatalogView(pickMeal: m.meal) { dish in
                    swapFor = nil
                    Task { await swap(m, dish) }
                }
            }
            .preferredColorScheme(.dark)
        }
    }

    private var dateStrip: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(-2..<6, id: \.self) { off in
                    let d = Calendar.current.date(byAdding: .day, value: off, to: Date())!
                    let s = FD.ymd.string(from: d)
                    Button { Haptic.tap(.light); withAnimation(.snappy) { selected = s } } label: {
                        VStack(spacing: 2) {
                            Text(d.formatted(.dateTime.weekday(.abbreviated).locale(Locale(identifier: "ru_RU")))).font(.caption2.weight(.semibold))
                            Text(d.formatted(.dateTime.day())).font(.headline)
                        }
                        .foregroundStyle(selected == s ? Color.black : .primary)
                        .frame(width: 46, height: 58)
                        .background(selected == s ? Color.lime : FD.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }

    private func mealCard(_ m: FDMeal) -> some View {
        FDCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                ZStack(alignment: .topLeading) {
                    RemoteImage(url: API.media(m.dish.photo), icon: "fork.knife")
                        .frame(height: 170).frame(maxWidth: .infinity).clipped()
                    Label(m.mealTitle.uppercased(), systemImage: FD.mealIcon(m.meal))
                        .font(.caption.weight(.heavy)).padding(.horizontal, 10).padding(.vertical, 6)
                        .background(.ultraThinMaterial, in: Capsule()).padding(12)
                }
                .clipShape(UnevenRoundedRectangle(topLeadingRadius: 24, topTrailingRadius: 24, style: .continuous))
                VStack(alignment: .leading, spacing: 10) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(m.dish.title).font(.title3.bold())
                            Text([m.dish.restaurant, m.dish.grams.map { "\(FD.n($0)) г" }].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        FoodMealStatusChip(meal: m)
                    }
                    if m.replaced == true {
                        Label("Блюдо заменено: исходное недоступно на кухне", systemImage: "arrow.triangle.2.circlepath").font(.caption).foregroundStyle(.orange)
                    }
                    HStack(spacing: 8) {
                        chip("\(FD.n(m.dish.kcal)) ккал", .lime)
                        chip("Б \(FD.n(m.dish.protein))", FD.pColor)
                        chip("Ж \(FD.n(m.dish.fat))", FD.fColor)
                        chip("У \(FD.n(m.dish.carbs))", FD.cColor)
                    }
                    if let ing = m.dish.ingredients, !ing.isEmpty {
                        Text(ing).font(.caption).foregroundStyle(.secondary).lineLimit(3)
                    }
                    if let a = m.dish.allergens, !a.isEmpty {
                        Label("Аллергены: " + a.map(FD.allergen).joined(separator: ", "), systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange)
                    }
                    HStack(spacing: 10) {
                        if m.status == "eaten" {
                            Button { Task { await mark(m, "uneaten") } } label: {
                                Label("Съедено", systemImage: "checkmark.circle.fill").font(.subheadline.bold()).foregroundStyle(Color.lime)
                            }
                        } else if m.status == "delivered" || m.status == "ordered" {
                            Button { Task { await mark(m, "eaten") } } label: {
                                Label("Я съел", systemImage: "fork.knife").font(.subheadline.bold()).foregroundStyle(.black)
                                    .padding(.horizontal, 16).padding(.vertical, 10).background(Color.lime, in: Capsule())
                            }
                        }
                        if let oid = m.orderId, m.status == "ordered" {
                            NavigationLink(value: FoodDest.track(oid)) {
                                Label("Отследить", systemImage: "location.fill").font(.subheadline.bold())
                                    .padding(.horizontal, 14).padding(.vertical, 10).background(FD.surface, in: Capsule())
                            }
                        }
                        Spacer()
                        if m.orderId == nil && m.status == "planned" && canSwap {
                            Button { swapFor = m } label: {
                                Label("Заменить", systemImage: "arrow.triangle.2.circlepath").font(.subheadline.weight(.semibold))
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
                .padding(16)
            }
        }
    }

    private func chip(_ t: String, _ c: Color) -> some View {
        Text(t).font(.caption.weight(.bold)).foregroundStyle(c)
            .padding(.horizontal, 9).padding(.vertical, 5).background(c.opacity(0.14), in: Capsule())
    }

    private func load() async {
        do { let d: FDDay = try await API.call("/fd/day", query: ["date": selected]); withAnimation(.spring(duration: 0.5)) { day = d; error = nil } }
        catch { self.error = error.localizedDescription }
    }

    private func mark(_ m: FDMeal, _ act: String) async {
        do {
            let d: FDDay = try await API.call("/fd/menu/\(m.id)/\(act)", method: "POST")
            if act == "eaten" { Haptic.success() } else { Haptic.tap(.light) }
            withAnimation(.spring(duration: 0.6)) { day = d }
            await store.load()
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func swap(_ m: FDMeal, _ dish: FDDish) async {
        do {
            let d: FDDay = try await API.call("/fd/menu/\(m.id)/swap", method: "POST", body: ["dish_id": dish.id])
            Haptic.success()
            withAnimation(.spring(duration: 0.5)) { day = d }
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Каталог

struct FoodCatalogView: View {
    var pickMeal: String? = nil
    var onPick: ((FDDish) -> Void)? = nil
    private struct Resp: Decodable { let items: [FDDish]; let restaurants: [FDRef] }
    @State private var items: [FDDish] = []
    @State private var restaurants: [FDRef] = []
    @State private var query = ""
    @State private var meal: String?
    @State private var restaurant: Int?
    @State private var kcalMax: Double = 1200
    @State private var proteinMin: Double = 0
    @State private var noAllergens: Set<String> = []
    @State private var favOnly = false
    @State private var sort = "new"
    @State private var filters = false
    @State private var open: FDDish?

    var body: some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                ForEach(items) { d in
                    Button { open = d } label: { dishTile(d) }.buttonStyle(.plain)
                }
            }
            .padding(16)
            if items.isEmpty {
                Text(onPick != nil ? "Нет подходящих блюд для замены" : "Ничего не найдено").foregroundStyle(.secondary).padding(.top, 40)
            }
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle(onPick != nil ? "Замена: \(FD.mealTitle(pickMeal))" : "Каталог")
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Блюдо или ингредиент")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Сортировка", selection: $sort) {
                        Text("Новые").tag("new"); Text("Меньше калорий").tag("kcal"); Text("Больше белка").tag("protein"); Text("Дешевле").tag("price")
                    }
                } label: { Image(systemName: "arrow.up.arrow.down").accessibilityLabel("Сортировка") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { filters = true } label: { Image(systemName: "line.3.horizontal.decrease.circle").accessibilityLabel("Фильтр") }
            }
        }
        .task(id: "\(query)|\(meal ?? "")|\(restaurant ?? 0)|\(kcalMax)|\(proteinMin)|\(noAllergens.sorted())|\(favOnly)|\(sort)") {
            try? await Task.sleep(for: .milliseconds(250))
            await load()
        }
        .onAppear { if let pickMeal { meal = pickMeal } }
        .sheet(isPresented: $filters) { filterSheet.presentationDetents([.medium, .large]).preferredColorScheme(.dark) }
        .sheet(item: $open) { d in
            FoodDishDetail(dish: d, pickTitle: onPick != nil ? "Поставить в меню" : nil) {
                open = nil
                onPick?(d)
            }
            .presentationDetents([.large])
            .preferredColorScheme(.dark)
        }
    }

    private func dishTile(_ d: FDDish) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ZStack(alignment: .topTrailing) {
                RemoteImage(url: API.media(d.photo), icon: "fork.knife")
                    .frame(height: 120).frame(maxWidth: .infinity).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                if d.fav == true { Image(systemName: "heart.fill").foregroundStyle(.red).padding(8) }
            }
            Text(d.title).font(.subheadline.weight(.semibold)).lineLimit(2).frame(height: 38, alignment: .top)
            Text("\(FD.n(d.kcal)) ккал · Б\(FD.n(d.protein)) Ж\(FD.n(d.fat)) У\(FD.n(d.carbs))").font(.caption2).foregroundStyle(.secondary)
            Text(d.restaurant?.name ?? "").font(.caption2).foregroundStyle(.tertiary).lineLimit(1)
        }
        .padding(8)
        .background(FD.surface, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private var filterSheet: some View {
        NavigationStack {
            Form {
                Section("Приём пищи") {
                    Picker("Приём пищи", selection: $meal) {
                        Text("Все").tag(String?.none)
                        ForEach(FD.meals.dropLast(), id: \.0) { Text($0.1).tag(String?.some($0.0)) }
                    }
                    .pickerStyle(.segmented)
                    .disabled(pickMeal != nil)
                }
                Section("Калории до \(Int(kcalMax)) ккал") { Slider(value: $kcalMax, in: 150...1500, step: 50).tint(.lime) }
                Section("Белок от \(Int(proteinMin)) г") { Slider(value: $proteinMin, in: 0...80, step: 5).tint(.lime) }
                Section("Ресторан") {
                    Picker("Ресторан", selection: $restaurant) {
                        Text("Все").tag(Int?.none)
                        ForEach(restaurants, id: \.id) { Text($0.name).tag(Int?.some($0.id)) }
                    }
                }
                Section("Без аллергенов") {
                    ForEach(FD.allergens, id: \.0) { a in
                        Toggle(a.1, isOn: Binding(get: { noAllergens.contains(a.0) }, set: { if $0 { noAllergens.insert(a.0) } else { noAllergens.remove(a.0) } }))
                            .tint(.lime)
                    }
                }
                Section { Toggle("Только избранное", isOn: $favOnly).tint(.lime) }
            }
            .navigationTitle("Фильтры")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { filters = false } } }
        }
    }

    private func load() async {
        var q: [String: String] = ["sort": sort, "kcal_max": "\(Int(kcalMax))"]
        if !query.isEmpty { q["q"] = query }
        if let meal { q["meal"] = meal }
        if let restaurant { q["restaurant"] = "\(restaurant)" }
        if proteinMin > 0 { q["protein_min"] = "\(Int(proteinMin))" }
        if !noAllergens.isEmpty { q["no"] = noAllergens.sorted().joined(separator: ",") }
        if favOnly { q["fav"] = "1" }
        if let r: Resp = try? await API.call("/fd/dishes", query: q) {
            withAnimation(.snappy) { items = r.items; restaurants = r.restaurants }
        }
    }
}

struct FoodDishDetail: View {
    @State var dish: FDDish
    var pickTitle: String? = nil
    var onPick: () -> Void = {}
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                RemoteImage(url: API.media(dish.photo), icon: "fork.knife")
                    .frame(height: 260).frame(maxWidth: .infinity).clipped()
                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .top) {
                        VStack(alignment: .leading, spacing: 3) {
                            Text(dish.title).font(.title2.bold())
                            Text([dish.restaurant?.name, dish.grams.map { "\(FD.n($0)) г" }, FD.mealTitle(dish.meal)].compactMap { $0 }.joined(separator: " · "))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button { Task { await fav() } } label: {
                            Image(systemName: dish.fav == true ? "heart.fill" : "heart").font(.title2).foregroundStyle(dish.fav == true ? .red : .secondary)
                                .contentTransition(.symbolEffect(.replace))
                        }
                    }
                    HStack(spacing: 10) {
                        box("\(FD.n(dish.kcal))", "ккал", .lime)
                        box("\(FD.n(dish.protein))", "белки", FD.pColor)
                        box("\(FD.n(dish.fat))", "жиры", FD.fColor)
                        box("\(FD.n(dish.carbs))", "углев.", FD.cColor)
                    }
                    if let a = dish.about, !a.isEmpty { Text(a).font(.subheadline) }
                    if let i = dish.ingredients, !i.isEmpty {
                        Text("Состав").font(.headline)
                        Text(i).font(.subheadline).foregroundStyle(.secondary)
                    }
                    if let a = dish.allergens, !a.isEmpty {
                        Label("Аллергены: " + a.map(FD.allergen).joined(separator: ", "), systemImage: "exclamationmark.triangle.fill")
                            .font(.subheadline).foregroundStyle(.orange)
                    }
                    if let t = pickTitle { FDPrimaryButton(title: t, icon: "arrow.triangle.2.circlepath", action: onPick).padding(.top, 8) }
                }
                .padding(.horizontal, 18)
            }
            .padding(.bottom, 30)
        }
        .background(FD.bg.ignoresSafeArea())
    }
    private func box(_ v: String, _ t: String, _ c: Color) -> some View {
        VStack(spacing: 2) {
            Text(v).font(.system(size: 22, weight: .bold, design: .rounded)).foregroundStyle(c)
            Text(t).font(.caption2).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity).padding(.vertical, 10).background(c.opacity(0.1), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
    private func fav() async {
        let on = dish.fav != true
        Haptic.tap(.light)
        let _: OK? = try? await API.call("/fd/dishes/\(dish.id)/fav", method: on ? "POST" : "DELETE")
        dish.fav = on
    }
}

// MARK: - Отслеживание доставки

struct FoodTrackView: View {
    let orderId: Int
    @State private var order: FDOrder?
    @State private var error: String?
    @State private var route: MKRoute?
    @State private var camera: MapCameraPosition = .automatic
    @State private var lastStatus: String?
    @State private var celebrate = false
    @Environment(\.openURL) private var openURL

    var body: some View {
        ScrollView {
            if let o = order {
                VStack(spacing: 14) {
                    map(o)
                    head(o)
                    timeline(o)
                    details(o)
                }
                .padding(16)
            } else { LoadingOrError(error: error) { Task { await load() } } }
        }
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle(order?.num.map { "Заказ \($0)" } ?? "Отслеживание")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // обновляем, пока экран открыт: координаты и ETA приходят от сервера
            while !Task.isCancelled {
                await load()
                try? await Task.sleep(for: .seconds(order?.onTheWay == true ? 5 : 15))
            }
        }
        .overlay {
            if celebrate {
                VStack(spacing: 12) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 90)).foregroundStyle(Color.lime)
                        .symbolEffect(.bounce, value: celebrate)
                    Text("Заказ доставлен").font(.title2.bold())
                    Text("Приятного аппетита! Отметьте блюда съеденными в меню").font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }
                .padding(30)
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                .transition(.scale.combined(with: .opacity))
                .onTapGesture { withAnimation { celebrate = false } }
            }
        }
    }

    @ViewBuilder private func map(_ o: FDOrder) -> some View {
        let home = o.address.flatMap { a in a.lat.flatMap { lat in a.lon.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } }
        let courier = o.courierLoc.map { CLLocationCoordinate2D(latitude: $0.lat, longitude: $0.lon) }
        let kitchen = o.restaurant.flatMap { r in r.lat.flatMap { lat in r.lon.map { CLLocationCoordinate2D(latitude: lat, longitude: $0) } } }
        if home != nil || courier != nil || kitchen != nil {
            Map(position: $camera) {
                if let kitchen { Annotation(o.restaurant?.name ?? "Кухня", coordinate: kitchen) { pin("frying.pan.fill", .orange) } }
                if let home { Annotation("Вы", coordinate: home) { pin("house.fill", Color(hex: 0x5AC8FA)) } }
                if let courier { Annotation(o.courier?.name ?? "Курьер", coordinate: courier) { pin("scooter", .lime).scaleEffect(1.15) } }
                if let route { MapPolyline(route.polyline).stroke(Color.lime, style: StrokeStyle(lineWidth: 5, lineCap: .round)) }
            }
            .mapStyle(.standard(elevation: .realistic, pointsOfInterest: .excludingAll))
            .frame(height: 300)
            .clipShape(RoundedRectangle(cornerRadius: 24, style: .continuous))
            .task(id: "\(courier?.latitude ?? 0),\(courier?.longitude ?? 0)") { await buildRoute(from: courier ?? kitchen, to: home) }
        } else {
            FDCard {
                Label(o.courierLoc == nil && o.onTheWay ? "Координаты курьера пока не приходят — показываем последний статус" : "Карта появится, когда курьер заберёт заказ",
                      systemImage: "map").font(.subheadline).foregroundStyle(.secondary)
            }
        }
    }

    private func pin(_ icon: String, _ c: Color) -> some View {
        Image(systemName: icon).font(.system(size: 15, weight: .bold)).foregroundStyle(.black)
            .frame(width: 34, height: 34).background(c, in: Circle())
            .overlay(Circle().stroke(.white, lineWidth: 2)).shadow(radius: 4)
    }

    private func head(_ o: FDOrder) -> some View {
        FDCard {
            HStack(spacing: 14) {
                Image(systemName: FD.statusIcon(o.status)).font(.title).foregroundStyle(Color.lime)
                    .frame(width: 56, height: 56).background(Color.lime.opacity(0.14), in: Circle())
                    .contentTransition(.symbolEffect(.replace))
                    .symbolEffect(.pulse, isActive: o.status == "near")
                VStack(alignment: .leading, spacing: 3) {
                    Text(o.statusTitle).font(.title3.bold()).contentTransition(.opacity)
                    if let km = o.distanceKm, o.onTheWay { Text(String(format: "%.1f км до вас", km)).font(.subheadline).foregroundStyle(.secondary) }
                    else { Text("\(FD.day(o.date)), \(o.slot ?? "")").font(.subheadline).foregroundStyle(.secondary) }
                }
                Spacer()
                if !o.finished, let eta = o.eta {
                    VStack(spacing: 0) {
                        Text(o.onTheWay ? "\(max(0, Int(eta.timeIntervalSinceNow / 60)))" : FD.time(o.etaAt))
                            .font(.system(size: o.onTheWay ? 32 : 22, weight: .bold, design: .rounded)).foregroundStyle(Color.lime)
                            .contentTransition(.numericText())
                        Text(o.onTheWay ? "мин" : "до").font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    private func timeline(_ o: FDOrder) -> some View {
        FDCard {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(Array(o.flow.enumerated()), id: \.element.key) { i, f in
                    let ev = o.events.last { $0.status == f.key }
                    let done = ev != nil
                    HStack(alignment: .top, spacing: 12) {
                        VStack(spacing: 0) {
                            Circle().fill(done ? Color.lime : Color.white.opacity(0.15)).frame(width: 12, height: 12)
                            if i < o.flow.count - 1 { Rectangle().fill(done ? Color.lime.opacity(0.5) : Color.white.opacity(0.1)).frame(width: 2, height: 26) }
                        }
                        Text(f.title).font(.subheadline.weight(done ? .semibold : .regular)).foregroundStyle(done ? .primary : .secondary)
                        Spacer()
                        if let ev { Text(FD.time(ev.at)).font(.caption.monospacedDigit()).foregroundStyle(.secondary) }
                    }
                }
                if let last = o.events.last, o.courierLoc == nil, o.onTheWay {
                    Text("Обновлено в \(FD.time(last.at))").font(.caption2).foregroundStyle(.tertiary).padding(.top, 6)
                }
            }
        }
    }

    private func details(_ o: FDOrder) -> some View {
        VStack(spacing: 14) {
            if let c = o.courier {
                FDCard {
                    HStack(spacing: 12) {
                        Avatar(url: API.media(c.photo), name: c.name ?? "", size: 44)
                        VStack(alignment: .leading) {
                            Text(c.name ?? "Курьер").font(.headline)
                            Text("Курьер").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if let p = c.phone, let u = URL(string: "tel:" + p.filter { $0.isNumber || $0 == "+" }) {
                            Button { openURL(u) } label: {
                                Image(systemName: "phone.fill").foregroundStyle(.black).frame(width: 44, height: 44).background(Color.lime, in: Circle())
                            }
                        }
                    }
                }
            }
            FDCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Заказ \(o.num ?? "")").font(.headline)
                    ForEach(o.items) { i in
                        HStack {
                            Text(FD.mealTitle(i.meal)).font(.caption.weight(.heavy)).foregroundStyle(.secondary).frame(width: 64, alignment: .leading)
                            Text(i.title).font(.subheadline)
                            Spacer()
                            Text("\(FD.n(i.kcal)) ккал").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    if let a = o.address {
                        Divider().overlay(FD.stroke)
                        Label(a.short, systemImage: "mappin.and.ellipse").font(.subheadline)
                        if let c = a.comment, !c.isEmpty { Text(c).font(.caption).foregroundStyle(.secondary) }
                    }
                }
            }
        }
    }

    private func load() async {
        do {
            let r: FDOrderResp = try await API.call("/fd/orders/\(orderId)")
            if let prev = lastStatus, prev != r.order.status {
                Haptic.success()
                if r.order.status == "delivered" { withAnimation(.spring(duration: 0.5, bounce: 0.35)) { celebrate = true } }
            }
            lastStatus = r.order.status
            withAnimation(.spring(duration: 0.5)) { order = r.order; error = nil }
            if let live = r.live { await FoodLive.sync(orderId: r.order.id, num: r.order.num ?? "", state: live) }
        } catch { self.error = error.localizedDescription }
    }

    private func buildRoute(from: CLLocationCoordinate2D?, to: CLLocationCoordinate2D?) async {
        guard let from, let to else { route = nil; return }
        let req = MKDirections.Request()
        req.source = MKMapItem(location: CLLocation(latitude: from.latitude, longitude: from.longitude), address: nil)
        req.destination = MKMapItem(location: CLLocation(latitude: to.latitude, longitude: to.longitude), address: nil)
        req.transportType = .automobile
        if let r = try? await MKDirections(request: req).calculate().routes.first {
            withAnimation { route = r }
        }
    }
}

// MARK: - История заказов

struct FoodOrdersView: View {
    private struct Item: Decodable, Identifiable { let id: Int; let num: String?; let date: String; let slot: String?; let status: String; let statusTitle: String? }
    private struct Resp: Decodable { let items: [Item] }
    @State private var items: [Item] = []
    var body: some View {
        List {
            if items.isEmpty { Text("Заказов пока нет").foregroundStyle(.secondary) }
            ForEach(items) { o in
                NavigationLink(value: FoodDest.track(o.id)) {
                    HStack {
                        Image(systemName: FD.statusIcon(o.status)).foregroundStyle(Color.lime).frame(width: 28)
                        VStack(alignment: .leading) {
                            Text("\(FD.day(o.date)) · \(o.slot ?? "")").font(.subheadline.weight(.semibold))
                            Text(o.statusTitle ?? o.status).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Text(o.num ?? "").font(.caption2.monospaced()).foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("История")
        .task { if let r: Resp = try? await API.call("/fd/orders") { items = r.items } }
    }
}

struct FoodNotifyView: View {
    private struct P: Codable { var subs = true; var menu = true; var orders = true; var delivery = true }
    @State private var p = P()
    @State private var loaded = false
    var body: some View {
        Form {
            Section {
                Toggle("Подписка: оформление, окончание, пауза", isOn: $p.subs)
                Toggle("Меню на завтра и замены блюд", isOn: $p.menu)
                Toggle("Кухня приняла и готовит заказ", isOn: $p.orders)
                Toggle("Курьер: забрал, в пути, рядом, доставлено", isOn: $p.delivery)
            } footer: { Text("Одно событие — одно уведомление: повторы сервер не отправляет.") }
        }
        .tint(.lime)
        .scrollContentBackground(.hidden)
        .background(FD.bg.ignoresSafeArea())
        .navigationTitle("Уведомления FOOD")
        .task {
            if let r: P = try? await API.call("/fd/notify") { p = r }
            loaded = true
        }
        .onChange(of: p.subs) { save() }
        .onChange(of: p.menu) { save() }
        .onChange(of: p.orders) { save() }
        .onChange(of: p.delivery) { save() }
    }
    private func save() {
        guard loaded else { return }
        Task { let _: P? = try? await API.call("/fd/notify", method: "PUT", body: ["subs": p.subs, "menu": p.menu, "orders": p.orders, "delivery": p.delivery]) }
    }
}
