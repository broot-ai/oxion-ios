import SwiftUI

// MARK: - Краткое содержание чата (как «богатые» сообщения Telegram)
// Заголовки, категории, таблицы тренировок, кнопки «Показать в чате», «В дневник», «Поделиться».
// Заметки — сообщения, которые начинаются с «@oxion». Период — меню «…» и календарь.

struct ChatSummary: Decodable {
    struct Item: Decodable, Hashable { let text: String; let msg: Int?; let day: String? }
    struct Section: Decodable, Hashable { let category: String; let title: String; let items: [Item] }
    struct Exercise: Decodable, Hashable {
        let name: String; let matched: Bool?
        let sets: Double?; let reps: Double?; let weight: Double?; let seconds: Double?; let km: Double?
    }
    struct Workout: Decodable, Hashable {
        let title: String; let groups: [String]?; let minutes: Double?
        let exercises: [Exercise]; let msg: Int?; let day: String?; let date: String?
    }
    struct Note: Decodable, Hashable { let msg: Int; let text: String; let day: String?; let by: String?; let mine: Bool? }
    struct Photo: Decodable, Hashable { let url: String; let msg: Int?; let day: String? }

    let id: Int?
    let headline: String?
    let sections: [Section]?
    let workouts: [Workout]?
    let notes: [Note]?
    let text: String
    let period: String?
    let from: Double?
    let to: Double?
    let count: Int?
    let photos: [Photo]?
    let peer: String?
    let empty: Bool?
    let hidden: Int?
    let reason: String?

    var isEmpty: Bool {
        (sections ?? []).isEmpty && (workouts ?? []).isEmpty && (notes ?? []).isEmpty && text.isEmpty
    }
}

/// Категории: подпись и значок
enum SummaryCat {
    static func icon(_ c: String) -> String {
        switch c {
        case "agreements": "hands.and.sparkles.fill"
        case "plans": "calendar"
        case "questions": "questionmark.bubble.fill"
        case "workouts": "dumbbell.fill"
        case "food": "fork.knife"
        case "health": "heart.fill"
        case "media": "photo.on.rectangle.angled"
        case "notes": "pin.fill"
        default: "text.bubble.fill"
        }
    }
    static func tint(_ c: String) -> Color {
        switch c {
        case "agreements": Color(hex: 0x34C759)
        case "plans": Color(hex: 0x0A84FF)
        case "questions": Color(hex: 0xFF9F0A)
        case "workouts": .lime
        case "food": Color(hex: 0x30D158)
        case "health": Color(hex: 0xFF375F)
        case "media": Color(hex: 0xBF5AF2)
        case "notes": Color(hex: 0xFFD60A)
        default: Color(hex: 0x8E8E93)
        }
    }
    static func title(_ c: String) -> String {
        switch c {
        case "agreements": "Договорённости"
        case "plans": "Планы и даты"
        case "questions": "Вопросы без ответа"
        case "workouts": "Тренировки"
        case "food": "Питание"
        case "health": "Самочувствие"
        case "media": "Фото и файлы"
        case "notes": "Заметки"
        default: "Прочее"
        }
    }
}

enum SummaryDay {
    static let iso: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"; return f
    }()
    static func title(_ d: String?) -> String {
        guard let d, let date = iso.date(from: d) else { return "Без даты" }
        if Calendar.current.isDateInToday(date) { return "Сегодня" }
        if Calendar.current.isDateInYesterday(date) { return "Вчера" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = Calendar.current.component(.year, from: date) == Calendar.current.component(.year, from: Date()) ? "d MMMM, EEEE" : "d MMMM yyyy"
        return f.string(from: date)
    }
    static func short(_ d: String?) -> String? {
        guard let d, let date = iso.date(from: d) else { return nil }
        if Calendar.current.isDateInToday(date) { return "сегодня" }
        if Calendar.current.isDateInYesterday(date) { return "вчера" }
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM"
        return f.string(from: date)
    }
}

/// Какой период сводки
struct SummaryRange: Equatable {
    var from: Date
    var to: Date
    var label: String

    static func days(_ n: Int, label: String) -> SummaryRange {
        let start = Calendar.current.date(byAdding: .day, value: -(n - 1), to: Calendar.current.startOfDay(for: Date()))!
        return SummaryRange(from: start, to: Date(), label: label)
    }
    static var yesterday: SummaryRange {
        let today = Calendar.current.startOfDay(for: Date())
        return SummaryRange(from: Calendar.current.date(byAdding: .day, value: -1, to: today)!, to: today.addingTimeInterval(-1), label: "Вчера")
    }
}

struct ChatSummarySheet: View {
    let chatId: Int
    let title: String
    /// открыть уже готовую сводку (по ссылке)
    var savedId: Int? = nil
    /// «Показать в чате»
    var onJump: (Int) -> Void = { _ in }
    /// для демо-скриншотов: готовая сводка без сети
    var demo: ChatSummary? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var data: ChatSummary?
    @State private var error: String?
    @State private var range: SummaryRange?
    @State private var calendar = false
    @State private var byDays = false
    @State private var filter = "all"
    @State private var adding: Set<Int> = []
    @State private var added: [Int: Int] = [:]

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    header
                    if let d = data {
                        if d.isEmpty {
                            Text(d.reason ?? "За этот период пересказывать нечего").foregroundStyle(.secondary)
                                .padding(.top, 8)
                        } else {
                            content(d)
                        }
                    } else if let error {
                        Label(error, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    } else {
                        skeleton
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 12)
                .animation(.smooth(duration: 0.35), value: data == nil)
            }
            .navigationTitle("«\(title)»")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                }
                ToolbarItem(placement: .primaryAction) { menu }
            }
            .safeAreaInset(edge: .bottom) {
                if let d = data, let id = d.id, !d.isEmpty {
                    ShareURLButton(kind: "summary", id: id, message: "Краткое содержание чата «\(title)»") {
                        Label("Поделиться сводкой", systemImage: "square.and.arrow.up")
                            .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
                    }
                    .buttonStyle(.glassProminent)
                    .tint(.lime)
                    .foregroundStyle(Color.onLime)
                    .padding(.horizontal, 20).padding(.bottom, 8)
                }
            }
            .sheet(isPresented: $calendar) {
                SummaryCalendarSheet(chatId: chatId) { r in
                    range = r
                    Task { await load() }
                }
            }
            .task { await load() }
        }
        .presentationDragIndicator(.visible)
    }

    // MARK: шапка

    private var header: some View {
        HStack(spacing: 10) {
            AIAvatar(size: 34, active: data == nil)
            VStack(alignment: .leading, spacing: 1) {
                Text("Краткое содержание").font(.title3.bold())
                Text(periodText).font(.subheadline).foregroundStyle(.secondary).contentTransition(.opacity)
            }
            Spacer()
        }
    }

    private var periodText: String {
        guard let d = data else { return range.map { "\($0.label) · читаю переписку…" } ?? "Читаю переписку…" }
        let n = d.count ?? 0
        if let r = range { return "\(r.label) · \(n) сообщ." }
        return d.period == "24 часа" ? "За последние 24 часа · \(n) сообщ." : "Последние \(n) сообщ."
    }

    private var menu: some View {
        Menu {
            Section("Период") {
                Button { setRange(nil) } label: { Label("Последние 24 часа", systemImage: "clock") }
                Button { setRange(.yesterday) } label: { Label("Вчера", systemImage: "sunset") }
                Button { setRange(.days(7, label: "За 7 дней")) } label: { Label("7 дней", systemImage: "7.circle") }
                Button { setRange(.days(30, label: "За 30 дней")) } label: { Label("30 дней", systemImage: "30.circle") }
            }
            Button { calendar = true } label: { Label("Показать календарь", systemImage: "calendar") }
            Divider()
            Picker("Вид", selection: $byDays) {
                Label("По темам", systemImage: "square.grid.2x2").tag(false)
                Label("По дням", systemImage: "calendar.day.timeline.left").tag(true)
            }
        } label: { Image(systemName: "ellipsis").accessibilityLabel("Ещё") }
    }

    private func setRange(_ r: SummaryRange?) {
        range = r
        Task { await load() }
    }

    // MARK: содержимое

    @ViewBuilder private func content(_ d: ChatSummary) -> some View {
        if let h = d.headline, !h.isEmpty {
            Text(h).font(.title2.weight(.bold)).fixedSize(horizontal: false, vertical: true)
        }
        if let ph = d.photos, !ph.isEmpty {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ph, id: \.self) { p in
                        Button { if let m = p.msg { jump(m) } } label: {
                            RemoteImage(url: API.media(p.url))
                                .frame(width: 70, height: 70)
                                .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
        chips(d)
        if byDays { daysView(d) } else { topicsView(d) }
        if (d.sections ?? []).isEmpty && (d.workouts ?? []).isEmpty && !d.text.isEmpty {
            Text(.init(d.text)).font(.body)
        }
        if let h = d.hidden, h > 0 {
            Label("\(h) сообщ. не учтено: их авторы не разрешили обработку ИИ", systemImage: "eye.slash")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// фильтр по категориям
    private func chips(_ d: ChatSummary) -> some View {
        var cats: [String] = ["all"]
        if !(d.notes ?? []).isEmpty { cats.append("notes") }
        if !(d.workouts ?? []).isEmpty { cats.append("workouts") }
        for s in d.sections ?? [] where !cats.contains(s.category) { cats.append(s.category) }
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(cats, id: \.self) { c in
                    Button {
                        withAnimation(.snappy) { filter = c }
                        Haptic.tap(.light)
                    } label: {
                        HStack(spacing: 5) {
                            if c != "all" { Image(systemName: SummaryCat.icon(c)).font(.caption) }
                            Text(c == "all" ? "Всё" : SummaryCat.title(c)).font(.subheadline.weight(.semibold))
                        }
                        .padding(.horizontal, 12).frame(height: 32)
                        .foregroundStyle(filter == c ? Color.onLime : .primary)
                        .background(filter == c ? Color.lime : Color.primary.opacity(0.08), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .opacity(cats.count > 2 ? 1 : 0)
        .frame(height: cats.count > 2 ? nil : 0)
    }

    private func show(_ c: String) -> Bool { filter == "all" || filter == c }

    @ViewBuilder private func topicsView(_ d: ChatSummary) -> some View {
        if show("notes"), let n = d.notes, !n.isEmpty {
            card("notes", title: "Заметки", count: n.count) {
                ForEach(n, id: \.self) { noteRow($0) }
            }
        }
        if show("workouts") {
            ForEach(Array((d.workouts ?? []).enumerated()), id: \.offset) { i, w in workoutCard(w, idx: i, sid: d.id) }
        }
        ForEach(d.sections ?? [], id: \.self) { s in
            if show(s.category) {
                card(s.category, title: s.title, count: s.items.count) {
                    ForEach(s.items, id: \.self) { itemRow($0, showDay: true) }
                }
            }
        }
    }

    /// всё вперемешку по дням: заметки, пункты и тренировки
    @ViewBuilder private func daysView(_ d: ChatSummary) -> some View {
        let days = Set((d.notes ?? []).compactMap(\.day) + (d.sections ?? []).flatMap { $0.items.compactMap(\.day) } + (d.workouts ?? []).compactMap(\.day)).sorted(by: >)
        ForEach(days, id: \.self) { day in
            VStack(alignment: .leading, spacing: 10) {
                Text(SummaryDay.title(day)).font(.headline)
                    .padding(.top, 6)
                let notes = (d.notes ?? []).filter { $0.day == day }
                if show("notes"), !notes.isEmpty {
                    card("notes", title: "Заметки", count: notes.count) { ForEach(notes, id: \.self) { noteRow($0) } }
                }
                if show("workouts") {
                    ForEach(Array((d.workouts ?? []).enumerated()).filter { $0.element.day == day }, id: \.offset) { i, w in workoutCard(w, idx: i, sid: d.id) }
                }
                ForEach(d.sections ?? [], id: \.self) { s in
                    let items = s.items.filter { $0.day == day }
                    if show(s.category), !items.isEmpty {
                        card(s.category, title: s.title, count: items.count) { ForEach(items, id: \.self) { itemRow($0, showDay: false) } }
                    }
                }
            }
        }
    }

    // MARK: блоки

    private func card<C: View>(_ cat: String, title: String, count: Int, @ViewBuilder _ body: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                Image(systemName: SummaryCat.icon(cat))
                    .font(.system(size: 13, weight: .bold))
                    .foregroundStyle(cat == "workouts" || cat == "notes" ? Color.black : .white)
                    .frame(width: 28, height: 28)
                    .background(SummaryCat.tint(cat), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(title).font(.headline)
                Spacer()
                Text("\(count)").font(.subheadline.monospacedDigit()).foregroundStyle(.secondary)
            }
            body()
        }
        .padding(14)
        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).stroke(Color.primary.opacity(0.06), lineWidth: 1))
    }

    private func itemRow(_ it: ChatSummary.Item, showDay: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Circle().fill(Color.primary.opacity(0.35)).frame(width: 5, height: 5).alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
            VStack(alignment: .leading, spacing: 4) {
                Text(.init(it.text)).font(.subheadline).fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 8) {
                    if showDay, let s = SummaryDay.short(it.day) {
                        Text(s).font(.caption).foregroundStyle(.secondary)
                    }
                    if let m = it.msg { jumpButton(m) }
                }
            }
            Spacer(minLength: 0)
        }
    }

    private func noteRow(_ n: ChatSummary.Note) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(n.text).font(.subheadline.weight(.medium)).fixedSize(horizontal: false, vertical: true)
            Text([n.by, SummaryDay.short(n.day)].compactMap { $0 }.joined(separator: " · "))
                .font(.caption).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                jumpButton(n.msg)
                Spacer()
                ShareURLButton(kind: "note", id: n.msg, message: "Заметка из OXION") {
                    Image(systemName: "square.and.arrow.up").font(.caption.weight(.semibold))
                        .frame(width: 28, height: 26)
                        .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Поделиться заметкой")
            }
        }
        .padding(10)
        .background(Color(hex: 0xFFD60A).opacity(0.10), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func jumpButton(_ m: Int) -> some View {
        Button { jump(m) } label: {
            Label("Показать в чате", systemImage: "arrow.turn.down.right")
                .font(.caption.weight(.semibold))
                .lineLimit(1).fixedSize()
                .padding(.horizontal, 9).frame(height: 26)
                .background(Color.primary.opacity(0.08), in: Capsule())
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.limeInk)
    }

    private func workoutCard(_ w: ChatSummary.Workout, idx: Int, sid: Int?) -> some View {
        card("workouts", title: w.title, count: w.exercises.count) {
            if let s = SummaryDay.short(w.day) {
                Text([s, w.minutes.map { "\(Int($0)) мин" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            // таблица: упражнение | подходы | повторы | вес
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 7) {
                GridRow {
                    Text("Упражнение"); Text("Подх."); Text("Повт."); Text("Вес")
                }
                .font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                Divider().gridCellUnsizedAxes(.horizontal)
                ForEach(w.exercises, id: \.self) { e in
                    GridRow {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(e.name).font(.subheadline).lineLimit(2)
                            if e.matched != true { Text("нет в базе").font(.caption2).foregroundStyle(.orange) }
                        }
                        Text(num(e.sets)).monospacedDigit()
                        Text(e.reps.map(num) ?? e.seconds.map { "\(num($0)) с" } ?? e.km.map { "\(num($0)) км" } ?? "—").monospacedDigit()
                        Text(e.weight.map { "\(num($0)) кг" } ?? "—").monospacedDigit()
                    }
                    .font(.subheadline)
                    .opacity(e.matched == true ? 1 : 0.6)
                }
            }
            // кнопки не обрезаются: если в строку не влезают — встают друг под другом
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 8) { workoutButtons(w, idx: idx, sid: sid) }
                VStack(alignment: .leading, spacing: 8) { workoutButtons(w, idx: idx, sid: sid) }
            }
        }
    }

    @ViewBuilder private func workoutButtons(_ w: ChatSummary.Workout, idx: Int, sid: Int?) -> some View {
                if let sid {
                    Button { Task { await addWorkout(sid: sid, idx: idx) } } label: {
                        HStack(spacing: 6) {
                            if adding.contains(idx) { ProgressView().controlSize(.small).tint(Color.onLime) }
                            else { Image(systemName: added[idx] != nil ? "checkmark" : "plus") }
                            Text(added[idx] != nil ? "В дневнике" : "Добавить в дневник").lineLimit(1).fixedSize()
                        }
                        .font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 14).frame(height: 36)
                        .foregroundStyle(Color.onLime)
                        .background(Color.lime, in: Capsule())
                    }
                    .buttonStyle(.plain)
                    .disabled(adding.contains(idx) || added[idx] != nil || !w.exercises.contains { $0.matched == true })
                }
                if let m = w.msg { jumpButton(m) }
    }

    private func num(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }

    private var skeleton: some View {
        VStack(alignment: .leading, spacing: 12) {
            RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.08)).frame(height: 24).frame(maxWidth: 260)
            ForEach(0..<3, id: \.self) { _ in
                RoundedRectangle(cornerRadius: 20).fill(Color.primary.opacity(0.06)).frame(height: 110)
            }
        }
        .phaseAnimator([0.45, 1.0]) { v, p in v.opacity(p) } animation: { _ in .easeInOut(duration: 0.8) }
    }

    // MARK: действия

    private func jump(_ m: Int) {
        Haptic.tap(.light)
        dismiss()
        Task {
            try? await Task.sleep(for: .milliseconds(350))
            onJump(m)
        }
    }

    private func addWorkout(sid: Int, idx: Int) async {
        struct R: Decodable { let workout_id: Int; let skipped: [String]?; let date: String? }
        adding.insert(idx)
        defer { adding.remove(idx) }
        do {
            let r: R = try await API.call("/chats/\(chatId)/summary/\(sid)/workout", method: "POST", body: ["idx": idx])
            added[idx] = r.workout_id
            Haptic.success()
            let skipped = r.skipped ?? []
            OxAlert.show(icon: "checkmark.circle.fill", title: "Тренировка в дневнике",
                         message: skipped.isEmpty ? "На \(SummaryDay.short(r.date) ?? "дату сообщения")" : "Не нашли в базе: " + skipped.joined(separator: ", "))
        } catch {
            OxAlert.error(error.localizedDescription)
        }
    }

    private func load() async {
        if let demo { data = demo; return }
        withAnimation { data = nil; error = nil; filter = "all" }
        do {
            let r: ChatSummary
            if let savedId, range == nil {
                r = try await API.call("/chats/\(chatId)/summary/\(savedId)")
            } else {
                var b: [String: Any] = [:]
                if let range {
                    b["from"] = Int(range.from.timeIntervalSince1970 * 1000)
                    b["to"] = Int(range.to.timeIntervalSince1970 * 1000)
                }
                r = try await API.call("/chats/\(chatId)/summary", method: "POST", body: b)
            }
            withAnimation(.smooth(duration: 0.35)) { data = r }
            Haptic.success()
        } catch {
            withAnimation { self.error = error.localizedDescription }
            Haptic.tap(.rigid)
        }
    }
}

// MARK: - Календарь (как «Показать календарь» в Telegram)

struct SummaryCalendarSheet: View {
    let chatId: Int
    var onPick: (SummaryRange) -> Void
    var demoDays: [Day]? = nil

    struct Day: Decodable { let day: String; let n: Int; let notes: Int; let photo: String? }
    private struct R: Decodable { let items: [Day] }

    @Environment(\.dismiss) private var dismiss
    @State private var days: [String: Day] = [:]
    @State private var start: Date?
    @State private var end: Date?
    @State private var loaded = false

    private let cal: Calendar = { var c = Calendar(identifier: .gregorian); c.firstWeekday = 2; c.locale = Locale(identifier: "ru_RU"); return c }()
    private var months: [Date] {
        let now = cal.date(from: cal.dateComponents([.year, .month], from: Date()))!
        return (0..<6).reversed().compactMap { cal.date(byAdding: .month, value: -$0, to: now) }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 22) {
                        ForEach(months, id: \.self) { m in month(m).id(m) }
                    }
                    .padding(.horizontal, 12)
                    .padding(.bottom, 90)
                }
                // открываемся на текущем месяце, как в Telegram
                .defaultScrollAnchor(.bottom)
            }
            .navigationTitle("Календарь")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                }
            }
            .safeAreaInset(edge: .bottom) { bottom }
            .task { await load() }
        }
        .presentationDragIndicator(.visible)
    }

    private var bottom: some View {
        VStack(spacing: 8) {
            if start == nil {
                Text("Нажмите на день, а потом на второй — получится период")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button {
                guard let r = selected else { return }
                dismiss()
                onPick(r)
            } label: {
                Text(selected.map { "Сводка: " + $0.label } ?? "Выберите день")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 50)
            }
            .buttonStyle(.glassProminent)
            .tint(.lime)
            .foregroundStyle(Color.onLime)
            .disabled(selected == nil)
        }
        .padding(.horizontal, 20).padding(.bottom, 8)
    }

    private var selected: SummaryRange? {
        guard let s = start else { return nil }
        let e = end ?? s
        let a = min(s, e), b = max(s, e)
        let to = min(Date(), cal.date(byAdding: .second, value: 86399, to: b)!)
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "d MMM"
        let label = cal.isDate(a, inSameDayAs: b) ? f.string(from: a) : "\(f.string(from: a)) – \(f.string(from: b))"
        return SummaryRange(from: a, to: to, label: label)
    }

    private func month(_ m: Date) -> some View {
        let f = DateFormatter(); f.locale = Locale(identifier: "ru_RU"); f.dateFormat = "LLLL yyyy"
        let first = cal.component(.weekday, from: m)
        let lead = (first - cal.firstWeekday + 7) % 7
        let count = cal.range(of: .day, in: .month, for: m)!.count
        return VStack(alignment: .center, spacing: 10) {
            Text(f.string(from: m).capitalized).font(.headline)
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 4), count: 7), spacing: 8) {
                // у каждой ячейки свой id: одинаковые числа в одной сетке SwiftUI выкидывает (терялись первые дни)
                ForEach(0..<7, id: \.self) { i in
                    Text(["п", "в", "с", "ч", "п", "с", "в"][i]).font(.caption).foregroundStyle(.secondary).id("h\(i)")
                }
                ForEach(0..<lead, id: \.self) { i in Color.clear.frame(height: 40).id("e\(i)") }
                ForEach(1...count, id: \.self) { d in
                    let date = cal.date(byAdding: .day, value: d - 1, to: m)!
                    cell(date, d).id("d\(d)")
                }
            }
        }
    }

    private func cell(_ date: Date, _ n: Int) -> some View {
        let key = SummaryDay.iso.string(from: date)
        let info = days[key]
        let future = date > Date()
        let inRange: Bool = {
            guard let s = start else { return false }
            let e = end ?? s
            return date >= min(s, e) && date <= max(s, e)
        }()
        return Button {
            guard !future else { return }
            Haptic.tap(.light)
            withAnimation(.snappy) {
                if start == nil || end != nil { start = date; end = nil }
                else if let s = start, abs(date.timeIntervalSince(s)) / 86400 > 92 { start = date }
                else { end = date }
            }
        } label: {
            ZStack {
                if let info {
                    // день с перепиской — тёмный кружок (с фото, если было), как в Telegram
                    Circle().fill(Color(white: 0.12))
                    if let p = info.photo {
                        RemoteImage(url: API.media(p)).clipShape(Circle()).overlay(Circle().fill(.black.opacity(0.35)))
                    }
                }
                if inRange { Circle().stroke(Color.lime, lineWidth: 3) }
                Text("\(n)").font(.system(size: 16, weight: info != nil ? .bold : .regular))
                    .foregroundStyle(info != nil ? .white : (future ? Color.secondary.opacity(0.5) : .primary))
                if let info, info.notes > 0 {
                    Circle().fill(Color.lime).frame(width: 7, height: 7).offset(x: 13, y: -13)
                }
            }
            .frame(width: 40, height: 40)
            .frame(maxWidth: .infinity)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(future)
    }

    private func load() async {
        if let demoDays { days = Dictionary(demoDays.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a }); start = Calendar.current.date(byAdding: .day, value: -6, to: Calendar.current.startOfDay(for: Date())); end = Calendar.current.startOfDay(for: Date()); return }
        let to = Int(Date().timeIntervalSince1970 * 1000)
        let from = Int((months.first ?? Date()).timeIntervalSince1970 * 1000)
        if let r: R = try? await API.call("/chats/\(chatId)/summary/days", query: ["from": String(from), "to": String(to)]) {
            days = Dictionary(r.items.map { ($0.day, $0) }, uniquingKeysWith: { a, _ in a })
        }
        loaded = true
    }
}
