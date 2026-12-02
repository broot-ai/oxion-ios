import SwiftUI

/// Экран по маршруту
struct ClipContentView: View {
    @Environment(ClipRouter.self) private var router

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                header
                Group {
                    switch router.screen {
                    case .home: ClipHome()
                    case .loading: ClipSkeleton()
                    case .exercise(let e): ExerciseScreen(e: e)
                    case .workout(let w): WorkoutScreen(w: w)
                    case .food(let f): FoodScreen(f: f)
                    case .product(let p): ProductScreen(p: p)
                    case .club(let c): ClubScreen(c: c)
                    case .trainer(let t): TrainerScreen(t: t)
                    case .user(let u): UserScreen(u: u)
                    case .promo(let title, let note): PromoScreen(title: title, note: note)
                    case .error(let text):
                        ContentUnavailableView {
                            Label("Не получилось", systemImage: "qrcode.viewfinder")
                        } description: { Text(text) } actions: {
                            Button("Что умеет OXION") { router.screen = .home }.buttonStyle(.glass)
                        }
                        .padding(.top, 40)
                    }
                }
                .transition(.opacity.combined(with: .move(edge: .bottom)))
            }
            .padding(.horizontal, 20)
            .padding(.top, 8)
            .padding(.bottom, 110)
            .animation(.smooth(duration: 0.35), value: router.screen)
        }
        .background(Color.oxBg)
    }

    private var header: some View {
        HStack(spacing: 8) {
            Image("ox-logo").resizable().scaledToFit().frame(width: 20, height: 26)
            Text("OXION").font(.headline.weight(.heavy)).tracking(2)
            Spacer()
            if router.screen != .home {
                Button { withAnimation { router.screen = .home } } label: {
                    Image(systemName: "square.grid.2x2").font(.headline).frame(width: 40, height: 40)
                }
                .buttonStyle(.plain)
                .glassEffect(.regular.interactive(), in: .circle)
                .accessibilityLabel("Возможности OXION")
            }
        }
        .padding(.top, 6)
    }
}

// MARK: - Главная App Clip: быстрый обзор возможностей

struct ClipHome: View {
    @Environment(ClipRouter.self) private var router
    private let features: [(String, String, String)] = [
        ("figure.strengthtraining.traditional", "Дневник тренировок", "Подходы, веса и рекорды по каждой мышце"),
        ("applewatch", "Apple Watch и «Здоровье»", "Пульс и калории во время тренировки"),
        ("person.2.fill", "Тренеры рядом", "Запись на занятия, чаты и видеозвонки"),
        ("fork.knife", "OXION FOOD", "Рационы под цель с доставкой"),
        ("sparkles", "ИИ-тренер", "План тренировок и разбор еды по фото"),
        ("trophy.fill", "Челленджи", "Командные цели и рейтинги"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 8) {
                Text("Тренируйтесь умнее").font(.largeTitle.bold())
                Text("Это лёгкая версия OXION — без установки. Попробуйте демо-тренировку или посмотрите питание.")
                    .foregroundStyle(Color.oxHint)
            }
            HStack(spacing: 12) {
                bigTile("play.fill", "Демо-тренировка", "35 минут, всё тело") { router.showDemo("start") }
                bigTile("leaf.fill", "Питание", "OXION FOOD") { router.showFood() }
            }
            Text("Возможности OXION").font(.title3.bold()).padding(.top, 4)
            LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                ForEach(features, id: \.1) { icon, title, sub in
                    VStack(alignment: .leading, spacing: 6) {
                        Image(systemName: icon).font(.title3).foregroundStyle(Color.lime)
                        Text(title).font(.subheadline.bold())
                        Text(sub).font(.caption).foregroundStyle(Color.oxHint)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .glassEffect(.regular, in: .rect(cornerRadius: 20))
                    .accessibilityElement(children: .combine)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("Другие тренировки").font(.title3.bold())
                ForEach([("upper", "Верх тела", "45 мин"), ("legs", "Ноги и ягодицы", "40 мин"), ("cardio", "Кардио и пресс", "30 мин")], id: \.0) { k, t, s in
                    Button { router.showDemo(k) } label: {
                        HStack {
                            Image(systemName: "dumbbell.fill").foregroundStyle(Color.lime).frame(width: 34)
                            VStack(alignment: .leading) { Text(t).font(.headline); Text(s).font(.caption).foregroundStyle(Color.oxHint) }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.oxHint)
                        }
                        .padding(14)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 18))
                }
            }
        }
    }

    private func bigTile(_ icon: String, _ title: String, _ sub: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).font(.title2.bold()).foregroundStyle(Color.onLime)
                    .frame(width: 44, height: 44).background(Color.lime, in: Circle())
                Spacer(minLength: 0)
                Text(title).font(.headline)
                Text(sub).font(.caption).foregroundStyle(Color.oxHint)
            }
            .frame(maxWidth: .infinity, minHeight: 140, alignment: .leading)
            .padding(16)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.tint(Color.lime.opacity(0.12)).interactive(), in: .rect(cornerRadius: 24))
    }
}

struct ClipSkeleton: View {
    @State private var on = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            RoundedRectangle(cornerRadius: 24).fill(Color.oxCard).frame(height: 220)
            RoundedRectangle(cornerRadius: 8).fill(Color.oxCard).frame(width: 220, height: 30)
            RoundedRectangle(cornerRadius: 8).fill(Color.oxCard).frame(height: 14)
            RoundedRectangle(cornerRadius: 8).fill(Color.oxCard).frame(width: 260, height: 14)
        }
        .opacity(on ? 0.5 : 1)
        .onAppear { withAnimation(.easeInOut(duration: 0.8).repeatForever()) { on = true } }
        .accessibilityLabel("Загрузка")
    }
}

// MARK: - Упражнение

struct ExerciseScreen: View {
    let e: ClipExercise
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let u = clipMediaURL(e.image) {
                AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { Color.oxCard }
                    .frame(maxWidth: .infinity).frame(height: 240)
                    .background(Color.oxCard, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .accessibilityHidden(true)
            }
            if let m = e.muscleName, !m.isEmpty { Chip(text: m) }
            Text(e.name).font(.largeTitle.bold())
            if let t = e.technique, !t.isEmpty {
                Text("Техника").font(.headline)
                Text(t).foregroundStyle(.secondary)
            }
            Note("В полном OXION упражнение можно добавить в тренировку, а камера посчитает повторы.")
        }
    }
}

// MARK: - Демо-тренировка с пошаговым режимом

struct WorkoutScreen: View {
    let w: ClipWorkout
    @State private var step: Int?
    @State private var setNo = 1
    @State private var rest = 0
    @State private var timer: Timer?
    @State private var finished = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Chip(text: "Демо-тренировка")
            Text(w.title).font(.largeTitle.bold())
            if let a = w.about { Text(a).foregroundStyle(.secondary) }
            if finished {
                VStack(spacing: 10) {
                    Image(systemName: "checkmark.seal.fill").font(.system(size: 60)).foregroundStyle(Color.onLime, Color.lime)
                        .symbolEffect(.bounce, value: finished)
                    Text("Тренировка завершена!").font(.title2.bold())
                    Text("В полном OXION она сохранится в дневник, а пульс и калории подтянутся из Apple Watch.")
                        .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                    Button("Пройти ещё раз") { withAnimation { finished = false } }.buttonStyle(.glass)
                }
                .frame(maxWidth: .infinity).padding(20)
                .glassEffect(.regular.tint(Color.lime.opacity(0.12)), in: .rect(cornerRadius: 26))
            } else if let i = step, w.items.indices.contains(i) {
                active(w.items[i], index: i)
            } else {
                ForEach(Array(w.items.enumerated()), id: \.element.id) { i, x in
                    HStack(spacing: 12) {
                        Text("\(i + 1)").font(.headline.monospacedDigit()).foregroundStyle(Color.lime)
                            .frame(width: 34, height: 34).background(Color.lime.opacity(0.15), in: RoundedRectangle(cornerRadius: 10))
                        VStack(alignment: .leading, spacing: 2) {
                            Text(x.name).font(.headline)
                            Text("\(x.muscleName ?? "") · \(x.sets) × \(x.reps)").font(.caption).foregroundStyle(Color.oxHint)
                        }
                        Spacer()
                    }
                    .padding(12)
                    .glassEffect(.regular, in: .rect(cornerRadius: 18))
                    .accessibilityElement(children: .combine)
                }
                Button { withAnimation(.snappy) { step = 0; setNo = 1 } } label: {
                    Label("Начать тренировку", systemImage: "play.fill").font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glassProminent).tint(.lime).foregroundStyle(Color.onLime)
            }
        }
        .onDisappear { timer?.invalidate() }
    }

    @ViewBuilder
    private func active(_ x: ClipWorkout.Item, index i: Int) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            ProgressView(value: Double(i), total: Double(w.items.count)).tint(.lime)
            if let u = clipMediaURL(x.image) {
                AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { Color.oxCard }
                    .frame(maxWidth: .infinity).frame(height: 200)
                    .clipShape(RoundedRectangle(cornerRadius: 22, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text(x.name).font(.title.bold())
            Text("Подход \(setNo) из \(x.sets) · \(x.reps)").font(.title3.monospacedDigit()).foregroundStyle(Color.lime)
                .contentTransition(.numericText())
            if let t = x.technique, !t.isEmpty { Text(t).font(.callout).foregroundStyle(.secondary).lineLimit(5) }
            if rest > 0 {
                Text("Отдых \(rest) с").font(.system(size: 44, weight: .bold, design: .rounded).monospacedDigit())
                    .frame(maxWidth: .infinity).contentTransition(.numericText(countsDown: true))
                Button("Пропустить отдых") { stopRest() }.frame(maxWidth: .infinity)
            } else {
                Button { done(x, index: i) } label: {
                    Label(setNo < x.sets ? "Подход выполнен" : (i + 1 < w.items.count ? "Следующее упражнение" : "Завершить"), systemImage: "checkmark")
                        .font(.headline).frame(maxWidth: .infinity, minHeight: 30)
                }
                .buttonStyle(.glassProminent).tint(.lime).foregroundStyle(Color.onLime)
            }
            Button("Прервать") { stopRest(); withAnimation { step = nil } }.foregroundStyle(Color.oxHint).frame(maxWidth: .infinity)
        }
        .sensoryFeedback(.success, trigger: setNo)
    }

    private func done(_ x: ClipWorkout.Item, index i: Int) {
        if setNo < x.sets {
            setNo += 1
            startRest(60)
        } else if i + 1 < w.items.count {
            withAnimation(.snappy) { step = i + 1; setNo = 1 }
            startRest(90)
        } else {
            withAnimation { step = nil }
            withAnimation(.spring(duration: 0.5, bounce: 0.4)) { finished = true }
        }
    }

    private func startRest(_ s: Int) {
        rest = s
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { t in
            Task { @MainActor in
                withAnimation { rest -= 1 }
                if rest <= 0 { t.invalidate() }
            }
        }
    }

    private func stopRest() { timer?.invalidate(); rest = 0 }
}

// MARK: - Питание

struct FoodScreen: View {
    let f: ClipFood
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Chip(text: "OXION FOOD")
            Text("Питание под вашу цель").font(.largeTitle.bold())
            Text("Рационы по калориям и БЖУ, готовят рестораны-партнёры, привозит курьер — его видно на карте и в Dynamic Island.")
                .foregroundStyle(.secondary)
            if f.plans.isEmpty { Note("Тарифы скоро появятся.") }
            ForEach(f.plans) { p in
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text(p.title).font(.title3.bold())
                        Spacer()
                        if let pr = p.price, pr > 0 { Text("\(pr.formatted()) ₽").font(.headline).foregroundStyle(Color.lime) }
                    }
                    if let m = p.meals { Text("\(m) приёмов пищи в день" + (p.days.map { " · \($0) дн." } ?? "")).font(.caption).foregroundStyle(Color.oxHint) }
                    ForEach(p.features ?? [], id: \.self) { Label($0, systemImage: "checkmark").font(.footnote) }
                }
                .padding(16)
                .glassEffect(.regular, in: .rect(cornerRadius: 22))
            }
            Note("Оформить подписку можно в полном OXION.")
        }
    }
}

// MARK: - Товар, клуб, тренер, профиль, реклама

struct ProductScreen: View {
    let p: ClipProduct
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let u = clipMediaURL(p.photo) {
                AsyncImage(url: u) { $0.resizable().scaledToFit() } placeholder: { Color.oxCard }
                    .frame(maxWidth: .infinity).frame(height: 260)
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .accessibilityHidden(true)
            }
            if let s = p.store { Chip(text: s + (p.city.map { " · " + $0 } ?? "")) }
            Text(p.title).font(.title.bold())
            if let pr = p.price, pr > 0 { Text("от \(pr.formatted()) ₽").font(.title2.bold()).foregroundStyle(Color.lime) }
            if let d = p.description, !d.isEmpty { Text(d).foregroundStyle(.secondary) }
            Note("Заказать с самовывозом или доставкой можно в полном OXION.")
        }
    }
}

struct ClubScreen: View {
    let c: ClipClub
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Image(systemName: "building.2.crop.circle.fill").font(.system(size: 54)).foregroundStyle(Color.lime)
            if let k = c.kindName, !k.isEmpty { Chip(text: k) }
            Text(c.name).font(.largeTitle.bold())
            let addr = [c.city, c.address].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
            if !addr.isEmpty { Label(addr, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary) }
            if let a = c.about, !a.isEmpty { Text(a).foregroundStyle(.secondary) }
            Note("Вступить в клуб и отмечать посещения можно в полном OXION.")
        }
    }
}

struct TrainerScreen: View {
    let t: ClipTrainer
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let u = clipMediaURL(t.photo) {
                AsyncImage(url: u) { $0.resizable().scaledToFill() } placeholder: { Color.oxCard }
                    .frame(maxWidth: .infinity).frame(height: 300).clipped()
                    .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                    .accessibilityHidden(true)
            }
            Text(t.name ?? "Тренер").font(.largeTitle.bold())
            HStack(spacing: 8) {
                if let p = t.price, p > 0 { Chip(text: "\(Int(p)) ₽") }
                if let e = t.experience, e > 0 { Chip(text: "\(Int(e)) лет опыта") }
                if let r = t.rating, r > 0 { Chip(text: String(format: "★ %.1f", r)) }
            }
            if let c = t.city { Label(c, systemImage: "mappin.and.ellipse").foregroundStyle(.secondary) }
            if let d = t.directions, !d.isEmpty { Text(d.joined(separator: " · ")).font(.subheadline) }
            if let b = t.bio, !b.isEmpty { Text(b).foregroundStyle(.secondary) }
            Note("Написать тренеру и записаться можно в полном OXION.")
        }
    }
}

struct UserScreen: View {
    let u: ClipUser
    var body: some View {
        VStack(spacing: 12) {
            AsyncImage(url: clipMediaURL(u.photo)) { $0.resizable().scaledToFill() } placeholder: {
                Image(systemName: "person.fill").font(.largeTitle).foregroundStyle(Color.oxHint)
            }
            .frame(width: 110, height: 110).background(Color.oxCard).clipShape(Circle())
            .accessibilityHidden(true)
            Text(u.name ?? "Пользователь OXION").font(.title.bold())
            if let n = u.username { Text("@" + n).foregroundStyle(Color.lime) }
            if let b = u.bio, !b.isEmpty { Text(b).foregroundStyle(.secondary).multilineTextAlignment(.center) }
            Note("Подписаться и написать можно в полном OXION.")
        }
        .frame(maxWidth: .infinity)
    }
}

struct PromoScreen: View {
    let title: String?
    let note: String?
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let title, !title.isEmpty {
                VStack(alignment: .leading, spacing: 8) {
                    Chip(text: "OXION")
                    Text(title).font(.largeTitle.bold())
                    if let note, !note.isEmpty { Text(note).foregroundStyle(.secondary) }
                }
                .padding(18)
                .glassEffect(.regular.tint(Color.lime.opacity(0.1)), in: .rect(cornerRadius: 26))
            }
            ClipHome()
        }
    }
}

// MARK: - Мелочи

struct Chip: View {
    let text: String
    var body: some View {
        Text(text).font(.subheadline.bold()).padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.lime.opacity(0.15), in: Capsule()).foregroundStyle(Color.lime)
    }
}

struct Note: View {
    let text: String
    init(_ t: String) { text = t }
    var body: some View {
        Label(text, systemImage: "arrow.down.app").font(.footnote).foregroundStyle(Color.oxHint).padding(.top, 4)
    }
}
