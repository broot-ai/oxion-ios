import SwiftUI

// MARK: - Посещения зала: модели

struct VisitSet: Decodable, Hashable {
    let weight: Double?
    let reps: Int?
    let duration: Int?
    let distance: Double?
}

struct VisitExercise: Decodable, Hashable {
    let name: String
    let type: String?
    let unit: String?
    let sets: [VisitSet]
}

struct VisitWorkout: Decodable, Identifiable, Hashable {
    let id: Int
    let workoutId: Int
    let title: String
    let startedAt: Double
    let finishedAt: Double?
    let durationS: Int?
    let exercises: [VisitExercise]?
}

struct GymVisit: Decodable, Identifiable, Hashable {
    struct Club: Decodable, Hashable { let id: Int; let name: String }
    let id: Int
    let status: String
    let inAt: Double
    let outAt: Double?
    let durationS: Int?
    let club: Club?
    let place: String
    let workouts: [VisitWorkout]
    let workoutS: Int?
    let now: Double?

    var inDate: Date { Date(timeIntervalSince1970: inAt / 1000) }
    var outDate: Date? { outAt.map { Date(timeIntervalSince1970: $0 / 1000) } }
    var active: Bool { status == "active" }
}

struct VisitStats: Decodable {
    let total: Int
    let timeS: Int
    let avgS: Int?
    let week: Int
    let month: Int
    let lastAt: Double?
    let longestS: Int?
    let longestId: Int?
}

struct NFCScanReply: Decodable {
    struct U: Decodable { let id: Int; let name: String; let photo: String? }
    let result: String
    let reason: String?
    let message: String?
    let visit: GymVisit?
    let user: U?
    let isSelf: Bool?
    let secure: Bool?
    let clubs: [PassStore.Club]?

    enum CodingKeys: String, CodingKey { case result, reason, message, visit, user, isSelf = "self", secure, clubs }
}

enum GymFmt {
    /// «1 ч 40 мин», «12 мин», «меньше минуты»
    static func duration(_ s: Int?) -> String {
        guard let s else { return "—" }
        let m = s / 60
        if m < 1 { return "меньше минуты" }
        let h = m / 60, mm = m % 60
        if h == 0 { return "\(mm) мин" }
        return mm == 0 ? "\(h) ч" : "\(h) ч \(mm) мин"
    }
    static func time(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        return Date(timeIntervalSince1970: ms / 1000).formatted(.dateTime.hour().minute())
    }
    static func day(_ ms: Double?) -> String {
        guard let ms else { return "—" }
        let d = Date(timeIntervalSince1970: ms / 1000)
        if Calendar.current.isDateInToday(d) { return "Сегодня" }
        if Calendar.current.isDateInYesterday(d) { return "Вчера" }
        return d.formatted(.dateTime.day().month(.wide).weekday(.abbreviated))
    }
    static func set(_ s: VisitSet, unit: String?) -> String {
        var parts: [String] = []
        if let w = s.weight { parts.append((w.rounded() == w ? String(Int(w)) : String(format: "%.1f", w)) + " " + (unit ?? "кг")) }
        if let r = s.reps { parts.append("\(r) повт.") }
        if let d = s.duration { parts.append(d >= 60 ? (d % 60 == 0 ? "\(d / 60) мин" : "\(d / 60) мин \(d % 60) с") : "\(d) с") }
        if let km = s.distance { parts.append(String(format: "%.2f км", km)) }
        return parts.isEmpty ? "—" : parts.joined(separator: " × ")
    }
}

// MARK: - Тренировка ↔ посещение: старт и финиш тренировки сообщаем серверу

@MainActor
enum GymVisits {
    static func workoutEvent(_ e: WorkoutEngine.Event, _ s: WorkoutState) {
        guard s.workoutId > 0, e == .started || e == .finished else { return }
        struct R: Decodable { let ok: Bool? }
        let body: [String: Any] = ["workout_id": s.workoutId, "event": e == .started ? "start" : "finish"]
        Task { let _: R? = try? await API.call("/visits/workout", method: "POST", body: body) }
    }
}

// MARK: - Экран сканирования NFC

struct NFCScanSheet: View {
    /// для скриншотов: готовый ответ сервера вместо настоящего сканирования
    var demo: NFCScanReply? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .idle
    @State private var nfc = OxNFC()
    @State private var clubId: Int?
    @State private var started = false
    @State private var showHistory = false

    enum Phase: Equatable {
        case idle, waiting, reading
        case done(NFCScanReplyBox)
        case failed(String, icon: String)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 22) {
                    content
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 26).padding(.horizontal, 18)
                        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .animation(.spring(duration: 0.45, bounce: 0.3), value: phase)

                    HStack(spacing: 12) {
                        Button { start() } label: {
                            Label(phase == .idle ? "Приложить метку" : "Приложить ещё", systemImage: "wave.3.right")
                                .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                        .buttonStyle(.borderedProminent).tint(.lime).foregroundStyle(Color.onLime).controlSize(.large)
                        .disabled(phase == .waiting || phase == .reading)
                    }
                    Button { showHistory = true } label: {
                        Label("История посещений", systemImage: "clock.arrow.circlepath").font(.subheadline.weight(.semibold))
                    }
                    .tint(.primary)
                }
                .padding(20)
            }
            .background(Color.oxBg.ignoresSafeArea())
            .navigationTitle("NFC")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                }
            }
            .navigationDestination(isPresented: $showHistory) { VisitsView() }
        }
        .presentationDetents([.large])
        .task {
            guard !started else { return }
            started = true
            if let demo { phase = .done(NFCScanReplyBox(reply: demo)); return }
            start()
        }
    }

    // MARK: состояния

    @ViewBuilder private var content: some View {
        switch phase {
        case .idle:
            stateView(icon: "wave.3.right", tint: .lime, title: "Отметка в зале",
                      text: "Приложите верхнюю часть iPhone к метке OXION — первое касание отмечает вход, второе — выход.")
        case .waiting:
            VStack(spacing: 16) {
                ZStack {
                    PulseRings()
                    Image(systemName: "wave.3.right")
                        .font(.system(size: 46, weight: .semibold))
                        .foregroundStyle(Color.lime)
                        .symbolEffect(.variableColor.iterative.reversing, options: .repeating)
                }
                .frame(height: 140)
                Text("Ожидание метки").font(.title3.bold())
                Text("Поднесите iPhone к метке и не убирайте пару секунд").font(.subheadline).foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
        case .reading:
            VStack(spacing: 16) {
                ProgressView().controlSize(.large).tint(.lime).frame(height: 140)
                Text("Считывание…").font(.title3.bold())
                Text("Проверяем метку на сервере").font(.subheadline).foregroundStyle(.secondary)
            }
        case .done(let box):
            result(box.reply)
        case .failed(let text, let icon):
            stateView(icon: icon, tint: .orange, title: "Не удалось считать", text: text)
        }
    }

    @ViewBuilder private func result(_ r: NFCScanReply) -> some View {
        switch r.result {
        case "in":
            VStack(spacing: 14) {
                bigIcon("figure.walk.arrival", tint: .lime)
                Text("Вход зарегистрирован").font(.title2.bold())
                personLine(r)
                if let v = r.visit {
                    Text("\(v.place) · в \(GymFmt.time(v.inAt))").font(.subheadline).foregroundStyle(.secondary)
                    VStack(spacing: 2) {
                        Text(timerInterval: v.inDate...Date.distantFuture, countsDown: false)
                            .font(.system(size: 44, weight: .heavy, design: .rounded).monospacedDigit())
                            .foregroundStyle(Color.lime)
                        Text("в зале").font(.caption).foregroundStyle(.secondary)
                    }
                }
                if r.secure == true { secureBadge }
            }
        case "out":
            VStack(spacing: 14) {
                bigIcon("figure.walk.departure", tint: Color(hex: 0x34C759))
                Text("Выход зарегистрирован").font(.title2.bold())
                personLine(r)
                if let v = r.visit {
                    Text(GymFmt.duration(v.durationS))
                        .font(.system(size: 40, weight: .heavy, design: .rounded))
                        .foregroundStyle(Color.lime)
                    Text("\(v.place) · \(GymFmt.time(v.inAt))–\(GymFmt.time(v.outAt))").font(.subheadline).foregroundStyle(.secondary)
                    if let w = v.workoutS {
                        Label("Тренировка: \(GymFmt.duration(w))", systemImage: "dumbbell.fill")
                            .font(.subheadline.weight(.semibold))
                            .padding(.horizontal, 12).padding(.vertical, 7)
                            .background(Color.lime.opacity(0.15), in: Capsule())
                    }
                }
                if r.secure == true { secureBadge }
            }
        case "debounce":
            stateView(icon: "hand.raised.fill", tint: .orange, title: "Уже отмечено", text: r.message ?? "Касание уже засчитано")
        case "unknown":
            stateView(icon: "questionmark.circle.fill", tint: .gray, title: "Неизвестная метка", text: r.message ?? "Метка не зарегистрирована в OXION")
        case "blocked":
            stateView(icon: "lock.fill", tint: Color(hex: 0xFF453A), title: "Метка заблокирована", text: r.message ?? "Обратитесь к администратору")
        case "need_club":
            VStack(spacing: 14) {
                bigIcon("building.2.fill", tint: .lime)
                Text("В каком клубе отмечаем?").font(.title3.bold())
                ForEach(r.clubs ?? []) { c in
                    Button {
                        clubId = c.id
                        start()
                    } label: {
                        Text(c.name).font(.headline).frame(maxWidth: .infinity).padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered).controlSize(.large)
                }
                Text("После выбора приложите метку ещё раз").font(.caption).foregroundStyle(.secondary)
            }
        default:
            stateView(icon: "xmark.octagon.fill", tint: Color(hex: 0xFF453A), title: "Метка недействительна", text: r.message ?? "Метку нельзя использовать")
        }
    }

    @ViewBuilder private func personLine(_ r: NFCScanReply) -> some View {
        if r.isSelf == false, let u = r.user {
            HStack(spacing: 10) {
                Avatar(url: API.media(u.photo), name: u.name, size: 36)
                Text(u.name).font(.headline)
            }
        }
    }

    private var secureBadge: some View {
        Label("Метка NTAG 424 DNA · подпись проверена", systemImage: "checkmark.shield.fill")
            .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
    }

    private func bigIcon(_ name: String, tint: Color) -> some View {
        Image(systemName: name)
            .font(.system(size: 46, weight: .semibold))
            .foregroundStyle(tint)
            .frame(width: 96, height: 96)
            .background(tint.opacity(0.15), in: Circle())
            .symbolEffect(.bounce, value: phase)
    }

    private func stateView(icon: String, tint: Color, title: String, text: String) -> some View {
        VStack(spacing: 14) {
            bigIcon(icon, tint: tint)
            Text(title).font(.title2.bold())
            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
    }

    // MARK: действие

    private func start() {
        guard OxNFC.available else {
            phase = .failed("На этом устройстве нет NFC. Отметка по метке работает на iPhone 7 и новее.", icon: "iphone.slash")
            Haptic.error()
            return
        }
        withAnimation { phase = .waiting }
        let club = clubId
        Task {
            var reply: NFCScanReply?
            do {
                _ = try await nfc.run(prompt: "Поднесите iPhone к метке OXION") { read in
                    await MainActor.run { withAnimation { phase = .reading } }
                    var body: [String: Any] = ["uid": read.uid, "records": read.records]
                    if let club { body["club_id"] = club }
                    let r: NFCScanReply = try await API.call("/nfc/scan", method: "POST", body: body)
                    reply = r
                    switch r.result {
                    case "in": return .finish("Вход зарегистрирован")
                    case "out": return .finish("Выход зарегистрирован · " + GymFmt.duration(r.visit?.durationS))
                    case "debounce": return .finish("Уже отмечено")
                    default: return .finish(r.message ?? "Готово")
                    }
                }
                if let reply {
                    withAnimation { phase = .done(NFCScanReplyBox(reply: reply)) }
                    if reply.result == "in" || reply.result == "out" { Haptic.success() } else { Haptic.error() }
                }
            } catch OxNFCError.cancelled {
                withAnimation { phase = .idle }
            } catch {
                withAnimation { phase = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription, icon: "exclamationmark.triangle.fill") }
                Haptic.error()
            }
        }
    }
}

/// Обёртка, чтобы состояние экрана было Equatable (для анимаций)
struct NFCScanReplyBox: Equatable {
    let id = UUID()
    let reply: NFCScanReply
    static func == (a: Self, b: Self) -> Bool { a.id == b.id }
}

/// Расходящиеся круги «ожидание метки»
struct PulseRings: View {
    @State private var go = false
    var body: some View {
        ZStack {
            ForEach(0..<3) { i in
                Circle()
                    .stroke(Color.lime.opacity(0.5), lineWidth: 2)
                    .frame(width: 70, height: 70)
                    .scaleEffect(go ? 2.0 : 0.8)
                    .opacity(go ? 0 : 0.9)
                    .animation(.easeOut(duration: 1.8).repeatForever(autoreverses: false).delay(Double(i) * 0.6), value: go)
            }
        }
        .onAppear { go = true }
    }
}

// MARK: - История посещений

struct VisitsView: View {
    /// для скриншотов: JSON ответа /visits вместо запроса к серверу
    var demoJSON: String? = nil
    private struct Reply: Decodable { let items: [GymVisit]; let active: GymVisit?; let stats: VisitStats?; let next: Double? }

    @State private var items: [GymVisit] = []
    @State private var active: GymVisit?
    @State private var stats: VisitStats?
    @State private var next: Double?
    @State private var loaded = false
    @State private var error: String?
    @State private var scanning = false
    @State private var loadingMore = false

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                if !loaded {
                    skeleton
                } else {
                    if let a = active { activeCard(a) }
                    if let s = stats { statsGrid(s) }
                    if let error { Text(error).font(.footnote).foregroundStyle(.orange) }
                    if items.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "figure.walk.arrival").font(.system(size: 44)).foregroundStyle(Color.lime)
                            Text("Посещений пока нет").font(.headline)
                            Text("Приложите NFC-метку на входе в зал — время в зале посчитается само.")
                                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 30)
                    } else {
                        Text("История").font(.title3.bold()).padding(.top, 4)
                        ForEach(items.filter { !$0.active }) { v in
                            NavigationLink { VisitDetailView(visitId: v.id, initial: v, offline: demoJSON != nil) } label: { VisitRow(v: v) }
                                .buttonStyle(.plain)
                                .onAppear { if v.id == items.last?.id { Task { await more() } } }
                        }
                        if loadingMore { ProgressView().frame(maxWidth: .infinity) }
                    }
                }
            }
            .padding(16)
        }
        .background(Color.oxBg.ignoresSafeArea())
        .navigationTitle("Посещения зала")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { scanning = true } label: { Label("NFC", systemImage: "wave.3.right") }
            }
        }
        .sheet(isPresented: $scanning, onDismiss: { Task { await load() } }) { NFCScanSheet() }
        .refreshable { await load() }
        .task { await load() }
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 16) {
            RoundedRectangle(cornerRadius: 24).fill(Color.oxCard2).frame(height: 120)
            LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 18).fill(Color.oxCard2).frame(height: 74) }
            }
            ForEach(0..<4, id: \.self) { _ in RoundedRectangle(cornerRadius: 20).fill(Color.oxCard2).frame(height: 78) }
        }
        .redacted(reason: .placeholder)
        .opacity(0.8)
        .phaseAnimator([0.5, 1.0]) { v, p in v.opacity(p) } animation: { _ in .easeInOut(duration: 0.9) }
    }

    private func activeCard(_ a: GymVisit) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Label("Вы в зале", systemImage: "dot.radiowaves.left.and.right").font(.subheadline.bold()).foregroundStyle(Color.lime)
                Spacer()
                Text(a.place).font(.caption).foregroundStyle(.secondary)
            }
            Text(timerInterval: a.inDate...Date.distantFuture, countsDown: false)
                .font(.system(size: 42, weight: .heavy, design: .rounded).monospacedDigit())
            HStack {
                Text("Вход в \(GymFmt.time(a.inAt))").font(.caption).foregroundStyle(.secondary)
                if let w = a.workouts.first {
                    Text("· тренировка с \(GymFmt.time(w.startedAt))").font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Завершить") {
                    OxAlert.confirm(icon: "figure.walk.departure", title: "Завершить посещение?", message: "Если вы ушли, а метку не приложили — отметим выход сейчас.", action: "Завершить") {
                        Task {
                            struct R: Decodable { let id: Int }
                            do { let _: R = try await API.call("/visits/active/close", method: "POST"); Haptic.success(); await load() }
                            catch { OxAlert.error(error.localizedDescription) }
                        }
                    }
                }
                .font(.caption.weight(.semibold)).buttonStyle(.bordered).controlSize(.small)
            }
        }
        .padding(18)
        .background(LinearGradient(colors: [Color.lime.opacity(0.22), Color.oxCard2], startPoint: .topLeading, endPoint: .bottomTrailing),
                    in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }

    private func statsGrid(_ s: VisitStats) -> some View {
        LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
            tile("Всего посещений", "\(s.total)", "number")
            tile("Время в зале", GymFmt.duration(s.timeS), "clock.fill")
            tile("В среднем", GymFmt.duration(s.avgS), "chart.bar.fill")
            tile("Неделя · месяц", "\(s.week) · \(s.month)", "calendar")
            tile("Последнее", s.lastAt.map { GymFmt.day($0) } ?? "—", "clock.arrow.circlepath")
            tile("Самая долгая", GymFmt.duration(s.longestS), "trophy.fill")
        }
    }

    private func tile(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.caption).foregroundStyle(Color.lime)
            Text(value).font(.system(size: 19, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        do {
            let r: Reply
            if let demoJSON {
                let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
                r = try d.decode(Reply.self, from: Data(demoJSON.utf8))
            } else {
                r = try await API.call("/visits")
            }
            withAnimation(.snappy) {
                items = r.items; active = r.active; stats = r.stats; next = r.next; error = nil; loaded = true
            }
        } catch {
            self.error = error.localizedDescription
            loaded = true
        }
    }

    private func more() async {
        guard let n = next, !loadingMore else { return }
        loadingMore = true
        defer { loadingMore = false }
        if let r: Reply = try? await API.call("/visits", query: ["before": String(Int(n))]) {
            items += r.items.filter { v in !items.contains { $0.id == v.id } }
            next = r.next
        }
    }
}

struct VisitRow: View {
    let v: GymVisit
    var body: some View {
        HStack(spacing: 14) {
            VStack(spacing: 2) {
                Text(v.inDate.formatted(.dateTime.day())).font(.system(size: 22, weight: .heavy, design: .rounded))
                Text(v.inDate.formatted(.dateTime.month(.abbreviated))).font(.caption2.weight(.semibold)).foregroundStyle(.secondary)
            }
            .frame(width: 52, height: 56)
            .background(Color.lime.opacity(0.12), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            VStack(alignment: .leading, spacing: 4) {
                Text(v.place).font(.headline).lineLimit(1)
                Text(v.status == "unclosed" ? "Вход \(GymFmt.time(v.inAt)) · выход не отмечен" : "\(GymFmt.time(v.inAt))–\(GymFmt.time(v.outAt))")
                    .font(.caption).foregroundStyle(.secondary)
                if !v.workouts.isEmpty {
                    Label(v.workouts.map(\.title).joined(separator: ", "), systemImage: "dumbbell.fill")
                        .font(.caption).foregroundStyle(Color.lime).lineLimit(1)
                }
            }
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(v.status == "unclosed" ? "—" : GymFmt.duration(v.durationS)).font(.subheadline.bold())
                if let w = v.workoutS { Text("трен. \(GymFmt.duration(w))").font(.caption2).foregroundStyle(.secondary) }
            }
            Image(systemName: "chevron.right").font(.caption).foregroundStyle(Color.oxHint)
        }
        .padding(14)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }
}

struct VisitDetailView: View {
    let visitId: Int
    var initial: GymVisit?
    var offline = false
    @State private var v: GymVisit?

    var body: some View {
        ScrollView {
            if let v = v ?? initial {
                VStack(alignment: .leading, spacing: 16) {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(GymFmt.day(v.inAt)).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        Text(v.place).font(.title2.bold())
                    }
                    HStack(spacing: 10) {
                        metric("Время пребывания", v.status == "unclosed" ? "выход не отмечен" : GymFmt.duration(v.durationS), "clock.fill")
                        metric("Тренировка", GymFmt.duration(v.workoutS), "dumbbell.fill")
                    }
                    // хронология
                    VStack(alignment: .leading, spacing: 0) {
                        step("Вход", GymFmt.time(v.inAt), "figure.walk.arrival", first: true)
                        ForEach(v.workouts) { w in
                            step("Начало тренировки «\(w.title)»", GymFmt.time(w.startedAt), "play.fill")
                            step("Завершение тренировки", GymFmt.time(w.finishedAt), "flag.checkered")
                        }
                        step(v.status == "unclosed" ? "Выход не отмечен" : "Выход", v.status == "unclosed" ? "—" : GymFmt.time(v.outAt), "figure.walk.departure", last: true)
                    }
                    .padding(16)
                    .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 22, style: .continuous))

                    ForEach(v.workouts) { w in
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Text(w.title).font(.headline)
                                Spacer()
                                Text(GymFmt.duration(w.durationS)).font(.subheadline).foregroundStyle(.secondary)
                            }
                            if let ex = w.exercises, !ex.isEmpty {
                                ForEach(Array(ex.enumerated()), id: \.offset) { _, e in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(e.name).font(.subheadline.weight(.semibold))
                                        ForEach(Array(e.sets.enumerated()), id: \.offset) { i, s in
                                            Text("\(i + 1). \(GymFmt.set(s, unit: e.unit))").font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                                        }
                                    }
                                }
                            } else if w.exercises != nil {
                                Text("В тренировке нет записанных подходов").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        .padding(16)
                        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                    }
                    if v.workouts.isEmpty {
                        Text("Во время этого посещения тренировку в OXION не запускали.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(16)
            } else {
                ProgressView().padding(.top, 80).frame(maxWidth: .infinity)
            }
        }
        .background(Color.oxBg.ignoresSafeArea())
        .navigationTitle("Посещение")
        .navigationBarTitleDisplayMode(.inline)
        .task { if !offline { v = try? await API.call("/visits/\(visitId)") } }
    }

    private func metric(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).foregroundStyle(Color.lime)
            Text(value).font(.system(size: 20, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func step(_ title: String, _ time: String, _ icon: String, first: Bool = false, last: Bool = false) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(spacing: 0) {
                Rectangle().fill(first ? .clear : Color.lime.opacity(0.3)).frame(width: 2, height: 8)
                Image(systemName: icon).font(.caption.bold()).foregroundStyle(Color.onLime)
                    .frame(width: 28, height: 28).background(Color.lime, in: Circle())
                Rectangle().fill(last ? .clear : Color.lime.opacity(0.3)).frame(width: 2, height: 14)
            }
            Text(title).font(.subheadline).padding(.top, 13)
            Spacer()
            Text(time).font(.subheadline.monospacedDigit().weight(.semibold)).padding(.top, 13)
        }
    }
}


// MARK: - Учёт зала (для владельца, админов и тренеров клуба)

struct ClubVisitsView: View {
    let clubId: Int
    var title: String = "Посещения зала"
    /// для скриншотов: JSON ответа вместо запроса
    var demoJSON: String? = nil

    struct Person: Decodable, Hashable { let id: Int; let name: String; let photo: String? }
    struct NowIn: Decodable, Hashable { let user: Person; let inAt: Double }
    struct Item: Decodable, Identifiable, Hashable {
        let id: Int; let user: Person; let inAt: Double; let outAt: Double?; let durationS: Int?; let status: String; let src: String?
    }
    struct Stats: Decodable { let today: Int; let week: Int; let month: Int; let peopleMonth: Int; let avgS: Int? }
    struct Tag: Decodable { let id: Int; let uid: String?; let status: String; let statusName: String?; let secure: Bool; let lastScanAt: Double? }
    private struct Reply: Decodable { let nowIn: [NowIn]; let stats: Stats; let items: [Item]; let tag: Tag? }

    @State private var data: Reply?
    @State private var error: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let d = data {
                    tagCard(d.tag)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        tile("Сейчас в зале", "\(d.nowIn.count)", "person.3.fill")
                        tile("Сегодня", "\(d.stats.today)", "sun.max.fill")
                        tile("За неделю", "\(d.stats.week)", "calendar")
                        tile("За 30 дней", "\(d.stats.month) · \(d.stats.peopleMonth) чел.", "chart.bar.fill")
                        tile("Среднее время", GymFmt.duration(d.stats.avgS), "clock.fill")
                    }
                    if !d.nowIn.isEmpty {
                        Text("Сейчас в зале").font(.title3.bold())
                        VStack(spacing: 0) {
                            ForEach(d.nowIn, id: \.self) { n in
                                HStack(spacing: 12) {
                                    Avatar(url: API.media(n.user.photo), name: n.user.name, size: 38)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(n.user.name).font(.subheadline.weight(.semibold))
                                        Text("вход в \(GymFmt.time(n.inAt))").font(.caption).foregroundStyle(.secondary)
                                    }
                                    Spacer()
                                    Text(timerInterval: Date(timeIntervalSince1970: n.inAt / 1000)...Date.distantFuture, countsDown: false)
                                        .font(.subheadline.monospacedDigit().weight(.bold)).foregroundStyle(Color.lime)
                                        .frame(width: 80, alignment: .trailing)
                                }
                                .padding(.vertical, 8)
                            }
                        }
                        .padding(.horizontal, 14).padding(.vertical, 6)
                        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    }
                    Text("Журнал").font(.title3.bold())
                    if d.items.isEmpty {
                        Text("Посещений пока нет. Повесьте метку зала на входе — каждый пришедший прикладывает к ней iPhone.")
                            .font(.subheadline).foregroundStyle(.secondary)
                    }
                    ForEach(d.items) { v in
                        HStack(spacing: 12) {
                            Avatar(url: API.media(v.user.photo), name: v.user.name, size: 36)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(v.user.name).font(.subheadline.weight(.semibold))
                                Text(GymFmt.day(v.inAt) + " · " + GymFmt.time(v.inAt) + (v.outAt != nil ? "–" + GymFmt.time(v.outAt) : ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text(v.status == "active" ? "в зале" : v.status == "unclosed" ? "без выхода" : GymFmt.duration(v.durationS))
                                .font(.caption.weight(.bold))
                                .foregroundStyle(v.status == "active" ? Color.lime : v.status == "unclosed" ? .orange : .primary)
                        }
                        .padding(12)
                        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                } else if let error {
                    ContentUnavailableView("Не удалось загрузить", systemImage: "exclamationmark.triangle", description: Text(error))
                } else {
                    ForEach(0..<6, id: \.self) { _ in RoundedRectangle(cornerRadius: 18).fill(Color.oxCard2).frame(height: 70) }
                        .redacted(reason: .placeholder)
                }
            }
            .padding(16)
        }
        .background(Color.oxBg.ignoresSafeArea())
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await load() }
        .task {
            await load()
            // «кто сейчас в зале» обновляем раз в 30 секунд, пока экран открыт
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(30))
                await load()
            }
        }
    }

    private func tagCard(_ t: Tag?) -> some View {
        HStack(spacing: 12) {
            IconBubble(icon: t?.secure == true ? "checkmark.shield.fill" : "wave.3.right", size: 42)
            VStack(alignment: .leading, spacing: 2) {
                Text(t == nil ? "У зала нет NFC-метки" : "Метка зала · \(t?.statusName ?? "")").font(.headline)
                Text(t == nil ? "Администратор OXION записывает её в NFC Manager — одна метка на зал" : "UID \(t?.uid ?? "—")" + (t?.lastScanAt.map { " · последнее касание " + GymFmt.time($0) } ?? ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(14)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
    }

    private func tile(_ title: String, _ value: String, _ icon: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Image(systemName: icon).font(.caption).foregroundStyle(Color.lime)
            Text(value).font(.system(size: 19, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.7)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }

    private func load() async {
        do {
            let r: Reply
            if let demoJSON {
                let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
                r = try d.decode(Reply.self, from: Data(demoJSON.utf8))
            } else {
                r = try await API.call("/visits/club/\(clubId)")
            }
            withAnimation(.snappy) { data = r; error = nil }
        } catch {
            if data == nil { self.error = error.localizedDescription }
        }
    }
}
