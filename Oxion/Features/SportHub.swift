import SwiftUI

// Спортивное ядро OXION: вкладки «Сегодня», «Тренировка», «Сообщество», спорт в чатах,
// подсказка про виджеты, первый запуск и простая статистика без личных данных.

// MARK: - Статистика (только «сколько раз за день», без идентификаторов)

enum Metrics {
    static func track(_ name: String) {
        guard API.token != nil else { return }
        Task.detached(priority: .utility) {
            let _: OK? = try? await API.call("/metrics", method: "POST", body: ["name": name])
        }
    }
}

extension Notification.Name {
    /// тренировка завершена — предложить отправить в чат
    static let oxionWorkoutFinished = Notification.Name("oxionWorkoutFinished")
}

// MARK: - «Тренируемся вместе»

@MainActor
enum LiveTogether {
    /// в какой чат объявить следующую начатую тренировку
    static var pendingChat: Int?

    static func event(_ e: WorkoutEngine.Event, _ s: WorkoutState) {
        switch e {
        case .started:
            Metrics.track("workout_start")
            if let c = pendingChat {
                pendingChat = nil
                Metrics.track("together_start")
                let wid = s.workoutId
                Task { let _: JSONValue? = try? await API.call("/chats/\(c)/live", method: "POST", body: ["workout_id": wid]) }
            }
        case .finished:
            Metrics.track("workout_finish")
            Task { let _: OK? = try? await API.call("/me/live", method: "DELETE") }
            WidgetPromo.workoutDone()
            NotificationCenter.default.post(name: .oxionWorkoutFinished, object: s.workoutId)
        default: break
        }
    }
}

// MARK: - Данные «Сегодня»

@MainActor @Observable
final class TodayStore {
    var stats: Stats?
    var today: [Workout] = []
    var recent: [Workout] = []
    var streak = 0
    var friends: FriendsActivity?
    var loaded = false

    func load() async {
        let cal = Calendar(identifier: .iso8601)
        let now = Date()
        let ws = cal.dateInterval(of: .weekOfYear, for: now)?.start ?? now
        let we = cal.date(byAdding: .day, value: 6, to: ws) ?? now
        let f = RU.dayFormatter
        let d = f.string(from: now)
        async let s: Stats? = try? API.call("/stats", query: ["from": f.string(from: ws), "to": f.string(from: we), "today": d])
        async let w: WorkoutsResponse? = try? API.call("/workouts", query: ["from": f.string(from: cal.date(byAdding: .day, value: -30, to: now) ?? now), "to": d])
        async let a: AchievementsResponse? = try? API.call("/achievements")
        async let fr: FriendsActivity? = try? API.call("/friends/activity")
        let (s1, w1, a1, f1) = await (s, w, a, fr)
        if let s1 { stats = s1 }
        if let w1 {
            today = w1.items.filter { $0.date == d }
            recent = Array(w1.items.filter { ($0.exCount ?? 0) > 0 }.sorted { $0.date > $1.date }.prefix(5))
        }
        if let a1 { streak = a1.streak ?? 0 }
        if let f1 { friends = f1 }
        loaded = true
    }

    /// тренировка по плану на сегодня (создана, но ещё без упражнений)
    var planned: Workout? { today.first { ($0.exCount ?? 0) == 0 } }
    var doneToday: Bool { today.contains { ($0.exCount ?? 0) > 0 } }
}

// MARK: - Главный блок «Сегодня»

struct TodayHeroCard: View {
    let store: TodayStore
    var onNew: () -> Void
    var onOpen: (Int) -> Void
    @Environment(AppModel.self) private var model
    @State private var engine = WorkoutEngine.shared

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text(kicker)
                    .font(.caption.weight(.bold)).textCase(.uppercase)
                    .foregroundStyle(Color.onLime.opacity(0.7))
                Spacer()
                Text(Date.now.formatted(.dateTime.weekday(.wide).day().month(.wide)))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(Color.onLime.opacity(0.7))
            }
            Text(title)
                .font(.system(size: 28, weight: .bold, design: .rounded))
                .foregroundStyle(Color.onLime)
                .lineLimit(2).minimumScaleFactor(0.8)
            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(Color.onLime.opacity(0.75))
                .lineLimit(2)
            Button(action: primary) {
                Label(buttonTitle, systemImage: engine.state != nil ? "arrow.forward.circle.fill" : "play.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
                    .foregroundStyle(Color.lime)
                    .background(Color.onLime, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(18)
        .background {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(LinearGradient(colors: [Color(hex: 0xC6F55A), Color.lime, Color(hex: 0x8FD12A)], startPoint: .topLeading, endPoint: .bottomTrailing))
                .overlay(alignment: .topTrailing) {
                    Image(systemName: "figure.strengthtraining.traditional")
                        .font(.system(size: 110, weight: .bold))
                        .foregroundStyle(Color.onLime.opacity(0.07))
                        .offset(x: 10, y: -6)
                }
                .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        }
    }

    private var kicker: String {
        if engine.state != nil { return "Идёт тренировка" }
        if store.planned != nil { return "По плану сегодня" }
        if store.doneToday { return "Сегодня сделано ✓" }
        return "Сегодня"
    }
    private var title: String {
        if let s = engine.state { return s.title }
        if let p = store.planned { return p.title?.isEmpty == false ? p.title! : "Тренировка" }
        if store.doneToday { return "Отличная работа!" }
        return "Время тренироваться"
    }
    private var subtitle: String {
        if engine.state != nil { return "Продолжите с того места, где остановились" }
        if let p = store.planned {
            let g = (p.groups ?? []).compactMap { MuscleNames.ru[$0] }.joined(separator: ", ")
            return [g.isEmpty ? nil : g, p.time.map { "в \($0)" }].compactMap { $0 }.joined(separator: " · ").ifEmpty("Тренировка уже в дневнике")
        }
        let w = store.stats?.workouts ?? 0, goal = max(1, model.me?.weekGoal ?? 3)
        if store.doneToday { return "Можно добавить ещё одну или отдохнуть — восстановление тоже часть плана" }
        if w >= goal { return "Цель недели выполнена: \(w) из \(goal). Можно сверх плана" }
        return "До цели недели: \(goal - w) \(RU.plural(goal - w, "тренировка", "тренировки", "тренировок"))"
    }
    private var buttonTitle: String {
        if engine.state != nil { return "Продолжить" }
        if store.planned != nil { return "Начать" }
        return store.doneToday ? "Ещё тренировка" : "Начать тренировку"
    }
    private func primary() {
        Haptic.tap(.medium)
        if engine.state != nil { model.handle(route: "workout"); return }
        if let p = store.planned { onOpen(p.id); return }
        onNew()
    }
}

/// «Сегодня» одной строкой: что по плану и кнопка
struct TodayRowCard: View {
    let store: TodayStore
    var onNew: () -> Void
    var onOpen: (Int) -> Void
    @Environment(AppModel.self) private var model
    @State private var engine = WorkoutEngine.shared

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: engine.state != nil ? "waveform.path.ecg" : (store.doneToday ? "checkmark" : "dumbbell.fill"))
                .font(.headline)
                .foregroundStyle(Color.onLime)
                .frame(width: 44, height: 44)
                .background(Color.lime, in: Circle())
            VStack(alignment: .leading, spacing: 1) {
                Text(engine.state != nil ? "Идёт тренировка" : (store.planned != nil ? "По плану сегодня" : (store.doneToday ? "Сегодня сделано" : "Сегодня")))
                    .font(.caption.weight(.semibold)).foregroundStyle(Color.oxHint)
                Text(engine.state?.title ?? (store.planned.map { $0.title?.isEmpty == false ? $0.title! : "Тренировка" } ?? (store.doneToday ? "Отличная работа!" : "Свободный день")))
                    .font(.headline).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button {
                Haptic.tap(.medium)
                if engine.state != nil { model.handle(route: "workout") }
                else if let p = store.planned { onOpen(p.id) }
                else { onNew() }
            } label: {
                Text(engine.state != nil ? "Продолжить" : (store.planned != nil ? "Начать" : "Записать"))
                    .font(.subheadline.bold())
                    .padding(.horizontal, 14).padding(.vertical, 8)
                    .foregroundStyle(Color.onLime)
                    .background(Color.lime, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(12)
        .oxCardBG(22)
    }
}

private extension String {
    func ifEmpty(_ s: String) -> String { isEmpty ? s : self }
}

enum MuscleNames {
    static let ru: [String: String] = [
        "chest": "Грудь", "back": "Спина", "legs": "Ноги", "shoulders": "Плечи", "arms": "Руки",
        "biceps": "Бицепс", "triceps": "Трицепс", "abs": "Пресс", "core": "Кор", "glutes": "Ягодицы",
        "cardio": "Кардио", "full": "Всё тело"
    ]
}

// MARK: - Кольца + серия (огонь)

struct RingsStreakRow: View {
    let store: TodayStore
    var goal: Int
    var onRings: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onRings) {
                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Text("Кольца").font(.headline)
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.oxHint)
                    }
                    ActivityRings(rings: TodayRings.make(store.stats, goal: goal))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .padding(.horizontal, 18)
                }
                .padding(12)
                .frame(maxWidth: .infinity)
                .frame(height: 150)
                .oxCardBG(24)
            }
            .buttonStyle(.plain)

            VStack(alignment: .leading, spacing: 4) {
                Text("Серия").font(.headline)
                Spacer(minLength: 0)
                HStack(alignment: .bottom, spacing: 2) {
                    AnimatedFire(size: 44).frame(width: 30, height: 38)
                    Text("\(store.streak)")
                        .font(.system(size: 30, weight: .bold, design: .rounded))
                        .contentTransition(.numericText())
                }
                Text(store.streak == 0 ? "Начните серию на этой неделе" : "\(RU.plural(store.streak, "неделя", "недели", "недель")) подряд с целью")
                    .font(.caption).foregroundStyle(Color.oxHint).lineLimit(2)
                weekDots.padding(.top, 4)
            }
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .frame(height: 150)
            .oxCardBG(24)
        }
    }
}

extension RingsStreakRow {
    /// дни этой недели: зелёный — была тренировка, обводка — сегодня
    var weekDots: some View {
        let cal = Calendar(identifier: .iso8601)
        let ws = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let done = Set(store.stats?.daysDone ?? [])
        return HStack(spacing: 5) {
            ForEach(0..<7, id: \.self) { i in
                let d = cal.date(byAdding: .day, value: i, to: ws) ?? .now
                Circle()
                    .fill(done.contains(RU.dayFormatter.string(from: d)) ? Color.lime : Color.primary.opacity(0.12))
                    .frame(width: 11, height: 11)
                    .overlay { if cal.isDateInToday(d) { Circle().stroke(Color.lime, lineWidth: 1.5).padding(-2.5) } }
            }
        }
    }
}

enum TodayRings {
    static func make(_ s: Stats?, goal: Int) -> [RingData] {
        let w = s?.workouts ?? 0, sets = s?.today?.sets ?? 0, kcal = s?.today?.calories ?? 0
        return [
            RingData(value: Double(w), max: Double(goal), color: Color(hex: 0xB2EE37), label: "Тренировки за неделю", text: "\(w) / \(goal)"),
            RingData(value: Double(sets), max: 20, color: Color(hex: 0x58F670), label: "Подходы сегодня", text: "\(sets) / 20"),
            RingData(value: Double(kcal), max: 500, color: Color(hex: 0x3FD6C9), label: "Ккал сегодня", text: "\(kcal) / 500")
        ]
    }
}

// MARK: - Друзья сегодня

struct FriendsTodayStrip: View {
    let data: FriendsActivity?
    var onOpen: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Друзья на этой неделе").font(.title3.weight(.semibold))
                Spacer()
                Button("Все", action: onOpen).font(.subheadline.weight(.semibold)).foregroundStyle(Color.limeInk)
            }
            if let f = data?.friends, !f.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 14) {
                        ForEach(f.prefix(12)) { fr in
                            Button(action: onOpen) {
                                VStack(spacing: 6) {
                                    ZStack {
                                        Circle().stroke(Color.primary.opacity(0.1), lineWidth: 4)
                                        Circle().trim(from: 0, to: min(1, Double(fr.week) / Double(max(1, fr.goal))))
                                            .stroke(Color.lime, style: StrokeStyle(lineWidth: 4, lineCap: .round))
                                            .rotationEffect(.degrees(-90))
                                        Avatar(url: API.media(fr.photo), name: fr.name ?? "?", size: 52)
                                    }
                                    .frame(width: 62, height: 62)
                                    .overlay(alignment: .bottomTrailing) {
                                        if (fr.setsToday ?? 0) > 0 {
                                            Text("🔥").font(.system(size: 15))
                                                .padding(2).background(Color.oxBg, in: Circle())
                                        }
                                    }
                                    Text(fr.name ?? "").font(.caption).lineLimit(1).frame(width: 66)
                                    Text("\(fr.week)/\(fr.goal)").font(.caption2.weight(.semibold)).foregroundStyle(Color.oxHint)
                                }
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.vertical, 2)
                }
            } else {
                Button(action: onOpen) {
                    HStack(spacing: 12) {
                        Image(systemName: "person.2.fill").font(.title3).foregroundStyle(Color.onLime)
                            .frame(width: 44, height: 44).background(Color.lime, in: Circle())
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Тренируйтесь с друзьями").font(.headline)
                            Text("Видно, кто сегодня тренировался — и подбадривать проще").font(.caption).foregroundStyle(Color.oxHint)
                        }
                        Spacer()
                        Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(Color.oxHint)
                    }
                    .padding(14).oxCardBG(22)
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Подсказка про виджеты

enum WidgetPromo {
    static var pending: Bool {
        get { UserDefaults.standard.bool(forKey: "widgetPromo.pending") && !UserDefaults.standard.bool(forKey: "widgetPromo.done") }
        set { UserDefaults.standard.set(newValue, forKey: "widgetPromo.pending") }
    }
    static func workoutDone() { if !UserDefaults.standard.bool(forKey: "widgetPromo.done") { pending = true } }
    static func dismiss() { UserDefaults.standard.set(true, forKey: "widgetPromo.done"); pending = false }
}

struct WidgetPromoCard: View {
    var onOpen: () -> Void
    var onClose: () -> Void
    var body: some View {
        HStack(spacing: 12) {
            ZStack {
                RoundedRectangle(cornerRadius: 12, style: .continuous).fill(Color.oxCard2)
                VStack(spacing: 0) {
                    AnimatedFire(size: 30).frame(width: 22, height: 26)
                    Text("5").font(.caption.bold())
                }
            }
            .frame(width: 52, height: 52)
            VStack(alignment: .leading, spacing: 2) {
                Text("Серия на экране блокировки").font(.headline)
                Text("Добавьте виджет — и огонь будет напоминать о тренировке").font(.caption).foregroundStyle(Color.oxHint)
            }
            Spacer(minLength: 0)
            Button(action: onClose) { Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(Color.oxHint) }
                .buttonStyle(.plain)
        }
        .padding(14)
        .contentShape(Rectangle())
        .onTapGesture(perform: onOpen)
        .oxCardBG(22)
        .onAppear { Metrics.track("widget_promo_shown") }
    }
}

struct WidgetHowToSheet: View {
    @Environment(\.dismiss) private var dismiss
    private let steps: [(String, String, String)] = [
        ("lock.iphone", "Экран блокировки", "Нажмите и держите экран блокировки → «Настроить» → «Экран блокировки» → поле под часами → OXION → «Серия» или «Кольца»."),
        ("apps.iphone", "Экран «Домой»", "Нажмите и держите пустое место → «Изменить» → «Добавить виджет» → найдите OXION → «Сегодня», «Кольца» или «Быстрые действия»."),
        ("switch.2", "Пункт управления", "Смахните вниз от правого угла → «+» → «Добавить элемент» → OXION → «Начать тренировку» или «Таймер отдыха»."),
        ("bed.double.fill", "Режим ожидания", "Поставьте iPhone на зарядку горизонтально — виджеты OXION появятся крупно.")
    ]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Text("Виджеты OXION показывают серию, кольца и ближайшую тренировку — без открытия приложения.")
                        .foregroundStyle(Color.oxHint)
                    ForEach(Array(steps.enumerated()), id: \.offset) { i, s in
                        HStack(alignment: .top, spacing: 14) {
                            Image(systemName: s.0).font(.title3).foregroundStyle(Color.onLime)
                                .frame(width: 44, height: 44).background(Color.lime, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                            VStack(alignment: .leading, spacing: 4) {
                                Text("\(i + 1). \(s.1)").font(.headline)
                                Text(s.2).font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
                .padding(20)
            }
            .navigationTitle("Добавить виджет")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { WidgetPromo.dismiss(); dismiss() } } }
            .background(Color.oxBg)
        }
        .onAppear { Metrics.track("widget_promo_open") }
    }
}

// MARK: - Вкладка «Тренировка»

struct WorkoutHubView: View {
    @Environment(AppModel.self) private var model
    @State private var store = TodayStore()
    @State private var engine = WorkoutEngine.shared
    @State private var newWorkout = false
    @State private var openWorkout: Int?
    @State private var together = false
    @State private var repeating: Int?
    private let demo: Bool
    init(demo: TodayStore? = nil) {
        _store = State(initialValue: demo ?? TodayStore())
        self.demo = demo != nil
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let s = engine.state {
                        Button { model.handle(route: "workout") } label: {
                            HStack(spacing: 12) {
                                Image(systemName: "waveform.path.ecg").font(.title2).foregroundStyle(Color.onLime)
                                    .frame(width: 48, height: 48).background(Color.lime, in: Circle())
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Идёт тренировка").font(.caption.weight(.bold)).foregroundStyle(Color.limeInk).textCase(.uppercase)
                                    Text(s.title).font(.headline)
                                }
                                Spacer()
                                Text("Продолжить").font(.subheadline.bold()).foregroundStyle(Color.limeInk)
                            }
                            .padding(14).oxCardBG(24)
                        }
                        .buttonStyle(.plain)
                    }

                    Button { newWorkout = true } label: {
                        VStack(spacing: 10) {
                            Image(systemName: "play.fill").font(.system(size: 34, weight: .bold))
                                .foregroundStyle(Color.lime)
                                .frame(width: 84, height: 84)
                                .background(Color.onLime, in: Circle())
                            Text("Начать тренировку").font(.title2.weight(.bold)).foregroundStyle(Color.onLime)
                            Text("Пустая — упражнения добавите по ходу").font(.subheadline).foregroundStyle(Color.onLime.opacity(0.7))
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26)
                        .background(LinearGradient(colors: [Color(hex: 0xC6F55A), Color.lime], startPoint: .top, endPoint: .bottom),
                                    in: RoundedRectangle(cornerRadius: 30, style: .continuous))
                    }
                    .buttonStyle(.plain)

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible(), spacing: 12)], spacing: 12) {
                        tile("figure.run", "Пробежка", "GPS, темп, пульс", Color(hex: 0x3FD6C9)) { model.sheet = .run }
                        tile("person.2.fill", "Вместе", "Друг видит ваш прогресс", Color(hex: 0xFF8A3D)) { together = true }
                        tile("figure.strengthtraining.functional", "Быстро: ноги", "Готовый набор", Color(hex: 0x58F670)) { model.handle(route: "workout/legs") }
                        tile("list.bullet.rectangle.portrait.fill", "Программа", "План на недели", Color(hex: 0x8E7CFF)) { model.sheet = .program }
                    }

                    if !store.today.filter({ ($0.exCount ?? 0) == 0 }).isEmpty {
                        section("По плану сегодня") {
                            ForEach(store.today.filter { ($0.exCount ?? 0) == 0 }) { w in
                                row(w, action: "Открыть") { openWorkout = w.id }
                            }
                        }
                    }
                    if !store.recent.isEmpty {
                        section("Повторить недавнюю") {
                            ForEach(store.recent) { w in
                                row(w, action: repeating == w.id ? "…" : "Повторить") { Task { await repeatWorkout(w.id) } }
                            }
                        }
                    }
                }
                .padding(16)
                .padding(.bottom, 30)
            }
            .background(Color.oxBg)
            .navigationTitle("Тренировка")
            .navigationDestination(item: $openWorkout) { id in WorkoutDetailView(workoutId: id) { Task { await store.load() } } }
            .sheet(isPresented: $newWorkout) { NewWorkoutSheet { id in Task { await store.load(); openWorkout = id } } }
            .sheet(isPresented: $together) {
                ChatPickSheet(title: "Тренироваться вместе", note: "Собеседники увидят, что вы тренируетесь, и сколько подходов сделали. Когда закончите — плашка исчезнет.") { chat in
                    LiveTogether.pendingChat = chat.id
                    together = false
                    Task { try? await Task.sleep(for: .milliseconds(400)); newWorkout = true }
                }
            }
            .task { if !demo { await store.load() } }
            .refreshable { if !demo { await store.load() } }
        }
    }

    private func tile(_ icon: String, _ title: String, _ sub: String, _ tint: Color, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 8) {
                Image(systemName: icon).font(.title3.bold()).foregroundStyle(tint)
                    .frame(width: 40, height: 40).background(tint.opacity(0.15), in: Circle())
                Text(title).font(.headline).lineLimit(1)
                Text(sub).font(.caption).foregroundStyle(Color.oxHint).lineLimit(1)
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .oxCardBG(22)
        }
        .buttonStyle(.plain)
    }

    private func section<C: View>(_ title: String, @ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title).font(.title3.weight(.semibold))
            VStack(spacing: 0) { c() }.oxCardBG(22)
        }
    }

    private func row(_ w: Workout, action: String, _ go: @escaping () -> Void) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(w.title?.isEmpty == false ? w.title! : "Тренировка").font(.headline).lineLimit(1)
                Text(RU.human(w.date) + ((w.exCount ?? 0) > 0 ? " · \(w.exCount!) упр." : "")).font(.caption).foregroundStyle(Color.oxHint)
            }
            Spacer()
            Button(action: go) {
                Text(action).font(.subheadline.bold()).padding(.horizontal, 14).padding(.vertical, 7)
                    .foregroundStyle(Color.onLime).background(Color.lime, in: Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 14).padding(.vertical, 10)
    }

    private func repeatWorkout(_ id: Int) async {
        repeating = id
        defer { repeating = nil }
        do {
            let w: WorkoutFull = try await API.call("/workouts/\(id)/repeat", method: "POST", body: ["date": RU.dayFormatter.string(from: Date())])
            Haptic.success()
            await store.load()
            openWorkout = w.id
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

// MARK: - Выбор чата

struct ChatPickSheet: View {
    let title: String
    var note: String? = nil
    var onPick: (ChatItem) -> Void
    @Environment(ChatsStore.self) private var chats
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var items: [ChatItem] {
        chats.items.filter { $0.peer.group != "channel" && $0.archived != true }
            .filter { query.isEmpty || ($0.peer.name ?? "").localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        NavigationStack {
            List {
                if let note { Text(note).font(.footnote).foregroundStyle(.secondary).listRowBackground(Color.clear) }
                ForEach(items) { c in
                    Button { Haptic.tap(.light); onPick(c) } label: {
                        HStack(spacing: 12) {
                            Avatar(url: API.media(c.peer.photo), name: c.peer.name ?? "?", size: 42)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(c.peer.name ?? "Чат").font(.headline).lineLimit(1)
                                if c.peer.group == "group" { Text("\(c.peer.members ?? 0) участников").font(.caption).foregroundStyle(.secondary) }
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .searchable(text: $query, prompt: "Поиск чата")
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } } }
            .task { if !chats.loaded { await chats.load() } }
        }
    }
}

// MARK: - После тренировки: отправить в чат

struct WorkoutShareBox: Identifiable { let id: Int }

struct PostWorkoutShareSheet: View {
    let workoutId: Int
    @Environment(\.dismiss) private var dismiss
    @State private var sentTo: Set<Int> = []

    var body: some View {
        ChatPickSheet(title: "Похвастаться в чате",
                      note: "🎉 Тренировка завершена! Отправьте карточку с подходами и объёмом — друзья увидят и поддержат.") { chat in
            guard !sentTo.contains(chat.id) else { return }
            Task {
                do {
                    let _: Message = try await API.call("/chats/\(chat.id)/messages", method: "POST", body: ["kind": "workout", "ref": workoutId])
                    sentTo.insert(chat.id)
                    Haptic.success()
                    Metrics.track("workout_shared")
                    OxAlert.show(icon: "paperplane.fill", title: "Отправлено", message: chat.peer.name ?? "")
                    dismiss()
                } catch { OxAlert.error(error.localizedDescription) }
            }
        }
    }
}

// MARK: - Вкладка «Сообщество»: лента, тренеры, челленджи

struct CommunityView: View {
    @Environment(AppModel.self) private var model
    var hideFeed: Bool

    private var segs: [(Int, String)] {
        hideFeed ? [(1, "Тренеры"), (2, "Челленджи")] : [(0, "Лента"), (1, "Тренеры"), (2, "Челленджи")]
    }

    var body: some View {
        @Bindable var model = model
        ZStack {
            switch hideFeed && model.communitySeg == 0 ? 1 : model.communitySeg {
            case 1: TrainersView()
            case 2: NavigationStack { ChallengesView().navigationTitle("Челленджи") }
            default: FeedView()
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            Picker("Раздел", selection: $model.communitySeg) {
                ForEach(segs, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, 16)
            .padding(.vertical, 6)
        }
    }
}

// MARK: - Спорт в чате: кто тренируется + лидеры недели

struct ChatSport: Decodable, Equatable {
    struct Leader: Decodable, Identifiable, Equatable { let id: Int; let name: String?; let photo: String?; let workouts: Int; let sets: Int; let volume: Int; let place: Int; let me: Bool? }
    struct Live: Decodable, Identifiable, Equatable { let id: Int; let name: String?; let photo: String?; let title: String?; let sets: Int; let startedAt: Double?; let me: Bool? }
    let leaders: [Leader]
    let live: [Live]
}

struct ChatSportBar: View {
    let chatId: Int
    var isChannel: Bool
    /// кнопки «Лидеры» и «Вместе» — только в группах; в личных чатах — лишь плашка, когда собеседник тренируется
    var isGroup = true
    var preset: ChatSport? = nil
    @Environment(AppModel.self) private var model
    @State private var data: ChatSport?
    @State private var leaders = false
    @State private var newWorkout = false
    @State private var openWorkout: Int?

    var body: some View {
        if !isChannel {
            VStack(spacing: 6) {
                ForEach(data?.live ?? []) { l in liveRow(l) }
                if isGroup {
                HStack(spacing: 8) {
                    chip("trophy.fill", leaderTitle) { leaders = true; Metrics.track("leaders_open") }
                    if !(data?.live.contains { $0.me == true } ?? false) {
                        chip("play.fill", "Тренируемся вместе") {
                            LiveTogether.pendingChat = chatId
                            if WorkoutEngine.shared.state != nil {
                                OxAlert.show(icon: "info.circle", title: "Уже идёт тренировка", message: "Объявим её в этом чате со следующей тренировки")
                            } else { newWorkout = true }
                        }
                    }
                    Spacer(minLength: 0)
                }
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 4)
            .task(id: chatId) {
                if let preset { data = preset; return }
                while !Task.isCancelled {
                    if let d: ChatSport = try? await API.call("/chats/\(chatId)/sport") {
                        withAnimation(.snappy) { data = d }
                    }
                    try? await Task.sleep(for: .seconds(20))
                }
            }
            .sheet(isPresented: $leaders) { LeadersSheet(data: data) }
            .sheet(isPresented: $newWorkout) { NewWorkoutSheet { id in model.workoutBox = AppModel.IdBox(id: id) } }
        }
    }

    private var leaderTitle: String {
        guard let d = data, let top = d.leaders.first, top.workouts > 0 else { return "Лидеры недели" }
        return "\(top.me == true ? "Вы" : (top.name ?? "")) · \(top.workouts)"
    }

    private func chip(_ icon: String, _ text: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(text, systemImage: icon)
                .font(.caption.weight(.semibold))
                .lineLimit(1)
                .padding(.horizontal, 11).padding(.vertical, 7)
        }
        .buttonStyle(.plain)
        .glassEffect(.regular.interactive(), in: .capsule)
    }

    private func liveRow(_ l: ChatSport.Live) -> some View {
        HStack(spacing: 10) {
            Avatar(url: API.media(l.photo), name: l.name ?? "?", size: 30)
                .overlay(alignment: .bottomTrailing) { Circle().fill(Color.lime).frame(width: 9, height: 9).overlay(Circle().stroke(Color.oxBg, lineWidth: 1.5)) }
            VStack(alignment: .leading, spacing: 0) {
                Text("\(l.me == true ? "Вы тренируетесь" : (l.name ?? "") + " тренируется") · \(l.title ?? "")")
                    .font(.caption.weight(.semibold)).lineLimit(1)
                TimelineView(.periodic(from: .now, by: 30)) { _ in
                    Text("\(l.sets) \(RU.plural(l.sets, "подход", "подхода", "подходов")) · \(minutes(l.startedAt)) мин")
                        .font(.caption2).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 0)
            if l.me != true {
                Button {
                    LiveTogether.pendingChat = chatId
                    if WorkoutEngine.shared.state == nil { newWorkout = true }
                    Haptic.tap(.medium)
                } label: {
                    Text("Присоединиться").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 6)
                        .foregroundStyle(Color.onLime).background(Color.lime, in: Capsule())
                }
                .buttonStyle(.plain)
            } else {
                Button { model.handle(route: "workout") } label: {
                    Text("Открыть").font(.caption.bold()).foregroundStyle(Color.limeInk)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(8)
        .glassEffect(.regular, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    private func minutes(_ ms: Double?) -> Int {
        guard let ms else { return 0 }
        return max(0, Int((Date().timeIntervalSince1970 * 1000 - ms) / 60000))
    }
}

struct LeadersSheet: View {
    let data: ChatSport?
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(data?.leaders ?? []) { l in
                        HStack(spacing: 12) {
                            Text(l.place <= 3 ? ["🥇", "🥈", "🥉"][l.place - 1] : "\(l.place)")
                                .font(l.place <= 3 ? .title2 : .headline).frame(width: 34)
                            Avatar(url: API.media(l.photo), name: l.name ?? "?", size: 40)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(l.me == true ? "Вы" : (l.name ?? "")).font(.headline)
                                Text("\(l.sets) подх. · \(l.volume) кг объём").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("\(l.workouts)").font(.title2.bold().monospacedDigit()).foregroundStyle(Color.limeInk)
                        }
                        .listRowBackground(l.me == true ? Color.lime.opacity(0.12) : nil)
                    }
                } footer: {
                    Text("Тренировки с подходами с понедельника. В списке только те, кто тренировался на этой неделе.")
                }
            }
            .navigationTitle("Лидеры недели")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}

// MARK: - Первый запуск: цель → план → первая тренировка

struct OnboardingGoalFlow: View {
    var onDone: () -> Void
    var startStep = 0
    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var goal = "strength"
    @State private var days = 3
    @State private var busy = false

    private let goals: [(String, String, String, String)] = [
        ("strength", "Сила и мышцы", "dumbbell.fill", "Грудь, спина, ноги — классика"),
        ("fat", "Похудение", "flame.fill", "Силовые + кардио"),
        ("endurance", "Выносливость", "figure.run", "Бег и круговые"),
        ("health", "Здоровье и тонус", "heart.fill", "Лёгкие тренировки всего тела")
    ]

    private var first: (String, [String]) {
        switch goal {
        case "fat": return ("Всё тело + кардио", ["full", "cardio"])
        case "endurance": return ("Круговая тренировка", ["full", "cardio"])
        case "health": return ("Всё тело, лёгкая", ["full"])
        default: return ("Грудь и трицепс", ["chest", "triceps"])
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            HStack {
                ForEach(0..<3) { i in Capsule().fill(i <= step ? Color.lime : Color.primary.opacity(0.15)).frame(height: 4) }
            }
            .padding(.top, 12)
            switch step {
            case 0:
                Text("Какая у вас цель?").font(.largeTitle.bold())
                ForEach(goals, id: \.0) { g in
                    Button { goal = g.0; Haptic.tap(.light) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: g.2).font(.title3).foregroundStyle(goal == g.0 ? Color.onLime : Color.limeInk)
                                .frame(width: 44, height: 44)
                                .background(goal == g.0 ? Color.lime : Color.lime.opacity(0.12), in: Circle())
                            VStack(alignment: .leading, spacing: 2) {
                                Text(g.1).font(.headline)
                                Text(g.3).font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if goal == g.0 { Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.limeInk) }
                        }
                        .padding(12)
                        .oxCardBG(20)
                    }
                    .buttonStyle(.plain)
                }
            case 1:
                Text("Сколько тренировок в неделю?").font(.largeTitle.bold())
                Text("Это ваша цель недели — кольцо и серия считаются по ней. Поменять можно в любой момент.").foregroundStyle(.secondary)
                HStack(spacing: 10) {
                    ForEach(2...6, id: \.self) { d in
                        Button { days = d; Haptic.tap(.light) } label: {
                            Text("\(d)").font(.title.bold())
                                .frame(maxWidth: .infinity).frame(height: 64)
                                .foregroundStyle(days == d ? Color.onLime : .primary)
                                .background(days == d ? Color.lime : Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            default:
                Text("Первая тренировка готова").font(.largeTitle.bold())
                VStack(alignment: .leading, spacing: 8) {
                    Text(first.0).font(.title2.bold()).foregroundStyle(Color.onLime)
                    Text(first.1.compactMap { MuscleNames.ru[$0] }.joined(separator: " · ")).foregroundStyle(Color.onLime.opacity(0.7))
                    Text("Упражнения подберёте в тренировке — или откройте справочник.").font(.footnote).foregroundStyle(Color.onLime.opacity(0.7))
                }
                .padding(18)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Color.lime, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
            }
            Spacer()
            Button { Task { await next() } } label: {
                OxBusyLabel(busy: busy, tint: Color.onLime) {
                    Text(step < 2 ? "Дальше" : "Начать первую тренировку").font(.headline)
                }
                .frame(maxWidth: .infinity).padding(.vertical, 16)
                .foregroundStyle(Color.onLime).background(Color.lime, in: Capsule())
            }
            .buttonStyle(.plain)
            .disabled(busy)
            Button(step < 2 ? "Пропустить" : "Позже") {
                Metrics.track("onboarding_skip")
                Onboarding.done = true
                onDone()
            }
            .frame(maxWidth: .infinity)
            .foregroundStyle(.secondary)
        }
        .padding(.horizontal, 22)
        .padding(.bottom, 16)
        .background(Color.oxBg.ignoresSafeArea())
        .animation(.snappy, value: step)
        .onAppear { if startStep > 0 { step = startStep } }
    }

    private func next() async {
        if step < 2 { step += 1; return }
        busy = true
        defer { busy = false }
        let _: OK? = try? await API.call("/me", method: "PATCH", body: ["week_goal": days])
        try? await model.refreshMe()
        Onboarding.done = true
        Metrics.track("onboarding_done")
        onDone()
        await model.quickWorkout(title: first.0, groups: first.1)
    }
}

enum Onboarding {
    static var done: Bool {
        get { UserDefaults.standard.bool(forKey: "onboarding.goal.done") }
        set { UserDefaults.standard.set(newValue, forKey: "onboarding.goal.done") }
    }
}
