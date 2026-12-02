import SwiftUI

// MARK: - Коллективные челленджи: одна общая цель на всех, каждый вносит сколько может

struct TeamChallenge: Decodable, Identifiable {
    struct Row: Decodable, Identifiable {
        let id: Int
        let name: String?
        let photo: String?
        let value: Double?
        let place: Int?
        let share: Double?
    }
    struct LogUser: Decodable { let id: Int; let name: String? }
    struct Log: Decodable, Identifiable { let id: Int; let amount: Double; let note: String?; let at: Double?; let user: LogUser }

    let id: Int
    let title: String
    let about: String?
    let kind: String
    let unit: String?
    let manual: Bool?
    let target: Double
    let starts: String?
    let ends: String?
    let emoji: String?
    let prize: String?
    let finished: Bool?
    let started: Bool?
    let members: Int?
    let joined: Bool?
    let total: Double?
    let my: Double?
    let place: Int?
    let board: [Row]?
    let log: [Log]?
    let canEdit: Bool?

    var progress: Double { target > 0 ? min(1, (total ?? 0) / target) : 0 }
    var icon: String { TeamKind(rawValue: kind)?.icon ?? "target" }
    var tint: Color { TeamKind(rawValue: kind)?.tint ?? .lime }

    func amount(_ v: Double?) -> String { TeamKind.format(v ?? 0, kind: kind, unit: unit) }
}

struct TeamChallengesResponse: Decodable { let items: [TeamChallenge]; let canCreate: Bool? }

enum TeamKind: String, CaseIterable, Identifiable {
    case steps, volume, weight_loss, workouts, km, custom
    var id: String { rawValue }
    var title: String {
        switch self {
        case .steps: "Шаги"
        case .volume: "Поднять вес"
        case .weight_loss: "Сбросить вес"
        case .workouts: "Тренировки"
        case .km: "Километры"
        case .custom: "Своё"
        }
    }
    var hint: String {
        switch self {
        case .steps: "Из «Здоровья» iPhone + можно добавить вручную"
        case .volume: "Сумма вес × повторы из дневника тренировок"
        case .weight_loss: "Разница между весом на старте и последним взвешиванием"
        case .workouts: "Каждая тренировка в дневнике"
        case .km: "Бег, ходьба, велосипед из дневника"
        case .custom: "Отжимания, приседания — участники вносят вручную"
        }
    }
    var icon: String {
        switch self {
        case .steps: "figure.walk"
        case .volume: "dumbbell.fill"
        case .weight_loss: "scalemass.fill"
        case .workouts: "flame.fill"
        case .km: "figure.run"
        case .custom: "star.fill"
        }
    }
    var tint: Color {
        switch self {
        case .steps: Color(hex: 0x3FD6C9)
        case .volume: .lime
        case .weight_loss: Color(hex: 0xFF9F0A)
        case .workouts: Color(hex: 0xFF5A4E)
        case .km: Color(hex: 0x0A84FF)
        case .custom: Color(hex: 0x8E7CFF)
        }
    }
    var defaultUnit: String {
        switch self { case .steps: "шагов"; case .volume, .weight_loss: "кг"; case .workouts: "тренировок"; case .km: "км"; case .custom: "раз" }
    }

    static func format(_ v: Double, kind: String, unit: String?) -> String {
        let nf = NumberFormatter()
        nf.numberStyle = .decimal
        nf.groupingSeparator = " "
        nf.maximumFractionDigits = v < 100 ? 1 : 0
        // большие веса — в тоннах
        if kind == "volume" && v >= 1000 {
            nf.maximumFractionDigits = v < 100_000 ? 1 : 0
            return (nf.string(from: NSNumber(value: v / 1000)) ?? "") + " т"
        }
        let u = unit ?? TeamKind(rawValue: kind)?.defaultUnit ?? ""
        return (nf.string(from: NSNumber(value: v)) ?? "\(Int(v))") + (u.isEmpty ? "" : " " + u)
    }
}

/// Блок «Общие цели» вверху экрана «Челленджи»
struct TeamChallengesSection: View {
    @State private var items: [TeamChallenge] = []
    @State private var canCreate = false
    @State private var creating = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !items.isEmpty || canCreate {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Общие цели").font(.title3.bold())
                        Text("Одна цель на всех — каждый вносит сколько может").font(.caption).foregroundStyle(Color.oxHint)
                    }
                    Spacer()
                    if canCreate {
                        Button { creating = true } label: {
                            Image(systemName: "plus").accessibilityLabel("Добавить").font(.headline.weight(.bold)).foregroundStyle(Color.onLime)
                                .frame(width: 36, height: 36).background(Color.lime, in: Circle())
                        }
                    }
                }
            }
            if items.isEmpty && canCreate {
                Text("Пока нет общих челленджей. Нажмите «+», чтобы создать первый.")
                    .font(.subheadline).foregroundStyle(Color.oxHint)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(16).oxCardBG(20)
            }
            ForEach(items) { c in
                NavigationLink { TeamChallengeDetailView(id: c.id) } label: { TeamChallengeCard(c: c) }
                    .buttonStyle(.plain)
            }
            if !items.isEmpty { Text("Личные челленджи").font(.title3.bold()).padding(.top, 6) }
        }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .oxTeamChallengesChanged)) { _ in Task { await load() } }
        .sheet(isPresented: $creating) { NavigationStack { TeamChallengeCreateView() } }
    }

    private func load() async {
        if let r: TeamChallengesResponse = try? await API.call("/team-challenges") {
            withAnimation { items = r.items; canCreate = r.canCreate ?? false }
        }
    }
}

extension Notification.Name { static let oxTeamChallengesChanged = Notification.Name("oxTeamChallengesChanged") }

struct TeamChallengeCard: View {
    let c: TeamChallenge
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                ZStack {
                    Circle().fill(c.tint.opacity(0.18)).frame(width: 46, height: 46)
                    if let e = c.emoji, !e.isEmpty { Text(e).font(.title2) }
                    else { Image(systemName: c.icon).font(.title3.weight(.semibold)).foregroundStyle(c.tint) }
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.title).font(.headline).foregroundStyle(.primary)
                    Text("Цель: " + c.amount(c.target)).font(.subheadline).foregroundStyle(Color.oxHint)
                }
                Spacer()
                if c.joined == true {
                    Text("Участвую").font(.caption.bold()).padding(.horizontal, 10).padding(.vertical, 5)
                        .background(Color.lime, in: Capsule()).foregroundStyle(Color.onLime)
                }
            }
            TeamProgressBar(value: c.progress, tint: c.tint)
            HStack {
                Text(c.amount(c.total)).font(.subheadline.weight(.bold))
                Text("из " + c.amount(c.target)).font(.subheadline).foregroundStyle(Color.oxHint)
                Spacer()
                Text("\(Int((c.progress * 100).rounded()))%").font(.subheadline.weight(.heavy)).foregroundStyle(c.tint)
            }
            HStack(spacing: 12) {
                Label("\(c.members ?? 0)", systemImage: "person.3.fill")
                if let s = c.starts, let e = c.ends { Label("\(RU.human(s)) — \(RU.human(e))", systemImage: "calendar") }
                if c.finished == true { Text("Завершён").bold() }
            }
            .font(.caption).foregroundStyle(Color.oxHint)
        }
        .padding(16)
        .oxCardBG(24)
    }
}

struct TeamProgressBar: View {
    let value: Double
    let tint: Color
    var height: CGFloat = 12
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.primary.opacity(0.08))
                Capsule().fill(LinearGradient(colors: [tint.opacity(0.75), tint], startPoint: .leading, endPoint: .trailing))
                    .frame(width: max(value > 0 ? height : 0, g.size.width * value))
            }
        }
        .frame(height: height)
        .animation(.spring(duration: 0.6), value: value)
    }
}

// MARK: - Экран челленджа

struct TeamChallengeDetailView: View {
    let id: Int
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var c: TeamChallenge?
    @State private var errorText: String?
    @State private var adding = false
    @State private var amountText = ""
    @State private var busy = false

    var body: some View {
        ScrollView {
            if let c { content(c).padding(16) }
            else { LoadingOrError(error: errorText) { Task { await load() } }.padding(.top, 60) }
        }
        .background(Color.oxBg)
        .navigationTitle(c?.title ?? "Челлендж")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if c?.canEdit == true {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button(role: .destructive) { remove() } label: { Label("Удалить челлендж", systemImage: "trash") }
                    } label: { Image(systemName: "ellipsis").accessibilityLabel("Ещё") }
                }
            }
        }
        .oxRefreshable { await load() }
        .task { await load() }
        .alert("Добавить вклад", isPresented: $adding) {
            TextField(c?.unit ?? "Количество", text: $amountText).keyboardType(.decimalPad)
            Button("Отмена", role: .cancel) {}
            Button("Добавить") { add() }
        } message: { Text("Сколько вы сделали — это прибавится к общему результату") }
    }

    @ViewBuilder private func content(_ c: TeamChallenge) -> some View {
        VStack(spacing: 16) {
            // общий результат
            VStack(spacing: 14) {
                ZStack {
                    Circle().stroke(Color.primary.opacity(0.08), lineWidth: 18)
                    Circle().trim(from: 0, to: c.progress)
                        .stroke(c.tint, style: StrokeStyle(lineWidth: 18, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.spring(duration: 0.8), value: c.progress)
                    VStack(spacing: 2) {
                        if let e = c.emoji, !e.isEmpty { Text(e).font(.title) }
                        else { Image(systemName: c.icon).font(.title2.weight(.bold)).foregroundStyle(c.tint) }
                        Text("\(Int((c.progress * 100).rounded()))%").font(.system(size: 40, weight: .black, design: .rounded))
                        Text("общий результат").font(.caption).foregroundStyle(Color.oxHint)
                    }
                }
                .frame(width: 210, height: 210)
                .padding(.top, 6)
                Text(c.amount(c.total)).font(.title2.bold())
                Text("из " + c.amount(c.target) + " · осталось " + c.amount(max(0, c.target - (c.total ?? 0))))
                    .font(.subheadline).foregroundStyle(Color.oxHint)
                HStack(spacing: 14) {
                    Label("\(c.members ?? 0) " + RU.plural(c.members ?? 0, "участник", "участника", "участников"), systemImage: "person.3.fill")
                    if let s = c.starts, let e = c.ends { Label("\(RU.human(s)) — \(RU.human(e))", systemImage: "calendar") }
                }
                .font(.caption).foregroundStyle(Color.oxHint)
            }
            .frame(maxWidth: .infinity)
            .padding(18)
            .oxCardBG(28)

            if let a = c.about, !a.isEmpty {
                Text(a).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading).padding(16).oxCardBG(20)
            }
            if let p = c.prize, !p.isEmpty {
                Label(p, systemImage: "gift.fill").font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: 0xF0A030))
                    .frame(maxWidth: .infinity, alignment: .leading).padding(16).oxCardBG(20)
            }

            // мой вклад и действия
            VStack(alignment: .leading, spacing: 12) {
                if c.joined == true {
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Мой вклад").font(.caption).foregroundStyle(Color.oxHint)
                            Text(c.amount(c.my)).font(.title3.bold())
                        }
                        Spacer()
                        if let p = c.place {
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("Место").font(.caption).foregroundStyle(Color.oxHint)
                                Text("#\(p)").font(.title3.bold()).foregroundStyle(c.tint)
                            }
                        }
                    }
                    Text(TeamKind(rawValue: c.kind)?.hint ?? "").font(.caption).foregroundStyle(Color.oxHint)
                    if c.manual == true && c.started == true && c.finished != true {
                        Button { amountText = ""; adding = true } label: {
                            Label("Добавить " + (c.unit ?? ""), systemImage: "plus.circle.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.onLime)
                        .background(Color.lime, in: Capsule())
                    } else if c.kind == "volume" || c.kind == "workouts" || c.kind == "km" {
                        Button { model.handle(route: "workout") } label: {
                            Label("Начать тренировку", systemImage: "play.fill")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 13)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.onLime)
                        .background(Color.lime, in: Capsule())
                    }
                    Button("Выйти из челленджа", role: .destructive) { join(false) }.font(.footnote)
                } else if c.finished == true {
                    Text("Челлендж завершён").font(.headline).frame(maxWidth: .infinity)
                } else {
                    Text(TeamKind(rawValue: c.kind)?.hint ?? "").font(.caption).foregroundStyle(Color.oxHint)
                    Button { join(true) } label: {
                        Text("Присоединиться").font(.headline).frame(maxWidth: .infinity).padding(.vertical, 14)
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.onLime)
                    .background(Color.lime, in: Capsule())
                    .disabled(busy)
                }
            }
            .padding(16)
            .oxCardBG(24)

            // таблица лидеров
            VStack(alignment: .leading, spacing: 10) {
                Text("Таблица лидеров").font(.headline)
                if (c.board ?? []).isEmpty {
                    Text("Пока никто не присоединился — будьте первым").font(.subheadline).foregroundStyle(Color.oxHint)
                }
                ForEach(c.board ?? []) { r in
                    HStack(spacing: 12) {
                        Text(medal(r.place ?? 0)).font(.headline.monospacedDigit()).frame(width: 30)
                        Avatar(url: API.media(r.photo), name: r.name ?? "", size: 38)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(r.name ?? "Участник").font(.subheadline.weight(r.id == model.me?.id ? .bold : .regular))
                            TeamProgressBar(value: min(1, (r.share ?? 0) / 100), tint: c.tint, height: 5)
                        }
                        Spacer()
                        VStack(alignment: .trailing, spacing: 1) {
                            Text(c.amount(r.value)).font(.subheadline.weight(.semibold))
                            Text(String(format: "%.1f%%", r.share ?? 0)).font(.caption2).foregroundStyle(Color.oxHint)
                        }
                    }
                    .contentShape(Rectangle())
                    .onTapGesture { model.handle(route: "user/\(r.id)") }
                }
            }
            .padding(16)
            .oxCardBG(24)

            if let log = c.log, !log.isEmpty, c.manual == true {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Последние вклады").font(.headline)
                    ForEach(log) { l in
                        HStack {
                            Text(l.user.name ?? "Участник").font(.subheadline)
                            Spacer()
                            Text("+" + c.amount(l.amount)).font(.subheadline.weight(.semibold)).foregroundStyle(c.tint)
                        }
                    }
                }
                .padding(16)
                .oxCardBG(24)
            }
        }
    }

    private func medal(_ p: Int) -> String {
        switch p { case 1: "🥇"; case 2: "🥈"; case 3: "🥉"; default: "\(p)" }
    }

    private func load() async {
        do { c = try await API.call("/team-challenges/\(id)") as TeamChallenge }
        catch { errorText = error.localizedDescription }
    }

    private func join(_ on: Bool) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let _: OK = try await API.call("/team-challenges/\(id)/join", method: on ? "POST" : "DELETE")
                if on { Haptic.success() }
                await load()
                NotificationCenter.default.post(name: .oxTeamChallengesChanged, object: nil)
            } catch { OxAlert.error(error.localizedDescription) }
        }
    }

    private func add() {
        let v = Double(amountText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")) ?? 0
        guard v > 0 else { return }
        Task {
            do {
                let _: OK = try await API.call("/team-challenges/\(id)/add", method: "POST", body: ["amount": v])
                Haptic.success()
                await load()
                NotificationCenter.default.post(name: .oxTeamChallengesChanged, object: nil)
            } catch { OxAlert.error(error.localizedDescription) }
        }
    }

    private func remove() {
        OxAlert.show(icon: "trash", tint: .red, title: "Удалить челлендж?", message: "Участники больше не увидят его", buttons: [
            OxAlertButton(title: "Удалить", role: .destructive) {
                Task {
                    do {
                        let _: OK = try await API.call("/team-challenges/\(id)", method: "DELETE")
                        NotificationCenter.default.post(name: .oxTeamChallengesChanged, object: nil)
                        dismiss()
                    } catch { OxAlert.error(error.localizedDescription) }
                }
            },
            OxAlertButton(title: "Отмена", role: .cancel) {}
        ])
    }
}

// MARK: - Создание (для администраторов)

struct TeamChallengeCreateView: View {
    @Environment(\.dismiss) private var dismiss
    @State private var kind: TeamKind = .steps
    @State private var title = ""
    @State private var about = ""
    @State private var targetText = ""
    @State private var unit = ""
    @State private var emoji = ""
    @State private var prize = ""
    @State private var starts = Date()
    @State private var ends = Date().addingTimeInterval(30 * 86400)
    @State private var busy = false

    private static let presets: [(TeamKind, String, String, String)] = [
        (.steps, "500 000 шагов вместе", "500000", "👟"),
        (.volume, "Поднимем 1 тонну", "1000", "🏋️"),
        (.weight_loss, "Скинем 500 кг", "500", "⚖️"),
        (.km, "1000 км всей командой", "1000", "🏃"),
        (.custom, "10 000 отжиманий", "10000", "💪")
    ]

    var body: some View {
        Form {
            Section("Быстрый старт") {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(Self.presets, id: \.1) { p in
                            Button {
                                kind = p.0; title = p.1; targetText = p.2; emoji = p.3
                                if p.0 == .custom { unit = "отжиманий" }
                            } label: {
                                Text(p.3 + " " + p.1).font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 12).padding(.vertical, 8)
                                    .background(p.0.tint.opacity(0.16), in: Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
            Section {
                Picker("Что считаем", selection: $kind) {
                    ForEach(TeamKind.allCases) { Label($0.title, systemImage: $0.icon).tag($0) }
                }
                Text(kind.hint).font(.caption).foregroundStyle(.secondary)
                if kind == .custom { TextField("Единица (отжиманий, приседаний…)", text: $unit) }
                HStack {
                    TextField("Общая цель", text: $targetText).keyboardType(.decimalPad)
                    Text(kind == .custom ? (unit.isEmpty ? "раз" : unit) : kind.defaultUnit).foregroundStyle(.secondary)
                }
            } header: { Text("Цель") } footer: {
                if kind == .volume { Text("1 тонна = 1000 кг") }
            }
            Section("Описание") {
                HStack {
                    TextField("😀", text: $emoji).frame(width: 44)
                    TextField("Название", text: $title)
                }
                TextField("Зачем и как участвовать", text: $about, axis: .vertical).lineLimit(2...6)
                TextField("Приз (необязательно)", text: $prize)
            }
            Section("Сроки") {
                DatePicker("Начало", selection: $starts, displayedComponents: .date)
                DatePicker("Конец", selection: $ends, in: starts..., displayedComponents: .date)
            }
        }
        .navigationTitle("Общий челлендж")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Создать") { create() }.disabled(busy || title.count < 3 || target <= 0)
            }
        }
    }

    private var target: Double { Double(targetText.replacingOccurrences(of: ",", with: ".").replacingOccurrences(of: " ", with: "")) ?? 0 }

    private func day(_ d: Date) -> String {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"; f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: d)
    }

    private func create() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let _: OK = try await API.call("/team-challenges", method: "POST", body: [
                    "kind": kind.rawValue, "title": title, "about": about, "target": target, "unit": unit,
                    "emoji": emoji, "prize": prize, "starts": day(starts), "ends": day(ends)
                ])
                Haptic.success()
                NotificationCenter.default.post(name: .oxTeamChallengesChanged, object: nil)
                dismiss()
            } catch { OxAlert.error(error.localizedDescription) }
        }
    }
}
