import SwiftUI

// MARK: - NFC Manager (только администратор платформы; сервер проверяет права сам)

struct NFCTagItem: Decodable, Identifiable, Hashable {
    struct U: Decodable, Hashable { let id: Int; let name: String; let photo: String? }
    struct C: Decodable, Hashable { let id: Int; let name: String }
    let id: Int
    let uid: String?
    let kind: String
    let secure: Bool
    let status: String
    let statusName: String
    let label: String?
    let user: U?
    let club: C?
    let createdAt: Double?
    let lastScanAt: Double?
    let scans: Int
    let visits: Int

    var title: String { user?.name ?? club?.name ?? "Без владельца" }
    var statusColor: Color {
        switch status {
        case "active": return Color(hex: 0x34C759)
        case "blocked": return Color(hex: 0xFF453A)
        case "pending": return .orange
        default: return .gray
        }
    }
}

struct NFCManagerView: View {
    /// для скриншотов: JSON ответа /admin/nfc/tags
    var demoJSON: String? = nil
    private struct Reply: Decodable { let items: [NFCTagItem]; let counts: [String: Int]?; let sdmKeys: Bool? }

    @State private var items: [NFCTagItem] = []
    @State private var counts: [String: Int] = [:]
    @State private var sdmKeys = false
    @State private var loaded = false
    @State private var query = ""
    @State private var status = ""
    @State private var kind = ""
    @State private var sort = "new"
    @State private var writing = false
    @State private var errorText: String?

    var body: some View {
        List {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        chip("Все", "", total: counts.values.reduce(0, +))
                        chip("Активные", "active", total: counts["active"] ?? 0)
                        chip("Заблокированные", "blocked", total: counts["blocked"] ?? 0)
                        chip("Ожидают записи", "pending", total: counts["pending"] ?? 0)
                        chip("Отвязанные", "unbound", total: counts["unbound"] ?? 0)
                    }
                }
                .listRowInsets(EdgeInsets(top: 4, leading: 16, bottom: 4, trailing: 16))
                .listRowBackground(Color.clear)
            }
            Section {
                if !loaded {
                    ForEach(0..<5, id: \.self) { _ in
                        HStack(spacing: 12) {
                            Circle().frame(width: 42, height: 42)
                            VStack(alignment: .leading, spacing: 6) { Text("Имя Фамилия"); Text("04A1B2C3D4E5F6") }
                        }
                        .redacted(reason: .placeholder)
                    }
                } else if items.isEmpty {
                    ContentUnavailableView("Меток нет", systemImage: "wave.3.right",
                                           description: Text(query.isEmpty ? "Нажмите «+», чтобы записать первую метку" : "Ничего не нашлось"))
                } else {
                    ForEach(items) { t in
                        NavigationLink { NFCTagDetailView(tagId: t.id, onChange: { Task { await load() } }) } label: { NFCTagRow(t: t) }
                    }
                }
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let errorText { Text(errorText).foregroundStyle(.orange) }
                    Text(sdmKeys ? "Ключи NTAG 424 DNA на сервере заданы — защищённые метки проверяются по подписи."
                                 : "Ключи NTAG 424 DNA на сервере не заданы: работают только обычные метки (NTAG 213/215/216).")
                }
            }
            Section {
                NavigationLink { NFCTagsAdminView() } label: {
                    Label("Старые метки клубов «oxion:…»", systemImage: "clock.arrow.circlepath")
                }
            } footer: {
                Text("Метки из прежнего раздела NFC check-in продолжают работать как метки зала.")
            }
        }
        .navigationTitle("NFC Manager")
        .searchable(text: $query, prompt: "Имя, ID пользователя, UID, зал")
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Picker("Тип", selection: $kind) {
                        Text("Все метки").tag("")
                        Text("Личные").tag("user")
                        Text("Метки зала").tag("gym")
                    }
                    Picker("Сортировка", selection: $sort) {
                        Text("Сначала новые").tag("new")
                        Text("Последнее сканирование").tag("scan")
                        Text("Больше сканирований").tag("scans")
                        Text("По имени").tag("name")
                    }
                } label: { Image(systemName: "line.3.horizontal.decrease.circle").accessibilityLabel("Фильтр и сортировка") }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button { writing = true } label: { Image(systemName: "plus").accessibilityLabel("Записать метку") }
            }
        }
        .sheet(isPresented: $writing) { NFCWriteSheet(onDone: { Task { await load() } }) }
        .task(id: "\(query)|\(status)|\(kind)|\(sort)") {
            if !query.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            await load()
        }
        .refreshable { await load() }
    }

    private func chip(_ title: String, _ value: String, total: Int) -> some View {
        Button {
            withAnimation(.snappy) { status = value }
        } label: {
            Text("\(title) \(total)")
                .font(.subheadline.weight(.semibold))
                .padding(.horizontal, 12).padding(.vertical, 7)
                .foregroundStyle(status == value ? Color.onLime : .primary)
                .background(status == value ? Color.lime : Color.oxCard2, in: Capsule())
        }
        .buttonStyle(.plain)
    }

    private func load() async {
        var q = ["sort": sort]
        if !query.isEmpty { q["q"] = query }
        if !status.isEmpty { q["status"] = status }
        if !kind.isEmpty { q["kind"] = kind }
        do {
            let r: Reply
            if let demoJSON {
                let d = JSONDecoder(); d.keyDecodingStrategy = .convertFromSnakeCase
                r = try d.decode(Reply.self, from: Data(demoJSON.utf8))
            } else {
                r = try await API.call("/admin/nfc/tags", query: q)
            }
            withAnimation(.snappy) {
                items = r.items; counts = r.counts ?? [:]; sdmKeys = r.sdmKeys ?? false; loaded = true; errorText = nil
            }
        } catch {
            errorText = error.localizedDescription
            loaded = true
        }
    }
}

struct NFCTagRow: View {
    let t: NFCTagItem
    var body: some View {
        HStack(spacing: 12) {
            if let u = t.user {
                Avatar(url: API.media(u.photo), name: u.name, size: 42)
            } else {
                IconBubble(icon: t.kind == "gym" ? "building.2.fill" : "wave.3.right", size: 42)
            }
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(t.title).font(.headline).lineLimit(1)
                    if t.secure { Image(systemName: "checkmark.shield.fill").font(.caption).foregroundStyle(Color.lime) }
                }
                Text(t.uid ?? "—").font(.caption.monospaced()).foregroundStyle(.secondary)
                Text("\(t.user.map { "ID \($0.id) · " } ?? "")посещений \(t.visits) · \(t.lastScanAt.map { "сканирование " + GymFmt.day($0).lowercased() } ?? "не сканировали")")
                    .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer()
            Text(t.statusName)
                .font(.caption2.weight(.bold))
                .foregroundStyle(t.statusColor)
                .padding(.horizontal, 8).padding(.vertical, 4)
                .background(t.statusColor.opacity(0.15), in: Capsule())
        }
    }
}

// MARK: - Карточка метки

struct NFCTagDetailView: View {
    let tagId: Int
    var onChange: () -> Void = {}

    private struct LogItem: Decodable, Hashable { let action: String; let at: Double; let user: String?; let by: String?; let note: String? }
    private struct ScanItem: Decodable, Hashable { let at: Double; let result: String; let by: String? }
    private struct Reply: Decodable { let tag: NFCTagItem; let log: [LogItem]; let scans: [ScanItem] }
    private struct One: Decodable { let tag: NFCTagItem }

    @State private var data: Reply?
    @State private var replacing = false
    @State private var busy = false

    var body: some View {
        List {
            if let d = data {
                let t = d.tag
                Section {
                    row("Владелец", t.user?.name ?? t.club?.name ?? "—")
                    if let u = t.user { row("ID пользователя", "\(u.id)") }
                    row("UID метки", t.uid ?? "—", mono: true)
                    row("Тип", t.kind == "gym" ? "Метка зала" : "Личная метка")
                    row("Защита", t.secure ? "NTAG 424 DNA (подпись AES)" : "Обычная (подписанная ссылка + UID)")
                    row("Зарегистрирована", t.createdAt.map { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .shortened) } ?? "—")
                    row("Статус", t.statusName, color: t.statusColor)
                    row("Последнее сканирование", t.lastScanAt.map { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .shortened) } ?? "—")
                    row("Сканирований", "\(t.scans)")
                    row("Посещений", "\(t.visits)")
                }
                Section {
                    if t.status == "active" {
                        Button { act("block", "Метка заблокирована") } label: { Label("Временно заблокировать", systemImage: "lock.fill") }
                    }
                    if t.status == "blocked" {
                        Button { act("activate", "Метка снова активна") } label: { Label("Активировать", systemImage: "lock.open.fill") }
                    }
                    if t.status != "unbound" && (t.user != nil || t.club != nil) {
                        Button { replacing = true } label: { Label("Заменить метку", systemImage: "arrow.triangle.2.circlepath") }
                    }
                    if t.status != "unbound" {
                        Button(role: .destructive) {
                            OxAlert.confirm(icon: "link.badge.plus", title: "Отвязать метку?", message: "Метка перестанет работать. Её можно будет записать другому человеку.",
                                            action: "Отвязать", destructive: true) { act("unbind", "Метка отвязана") }
                        } label: { Label("Отвязать", systemImage: "xmark.circle.fill") }
                    }
                } footer: {
                    if busy { ProgressView() }
                }
                Section("Журнал") {
                    if d.log.isEmpty { Text("Записей нет").foregroundStyle(.secondary) }
                    ForEach(d.log, id: \.self) { l in
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.actionName(l.action) + (l.user.map { " · " + $0 } ?? "")).font(.subheadline)
                            Text(Date(timeIntervalSince1970: l.at / 1000).formatted(date: .abbreviated, time: .shortened) + (l.by.map { " · " + $0 } ?? "") + (l.note.map { " · " + $0 } ?? ""))
                                .font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
                Section("Сканирования") {
                    if d.scans.isEmpty { Text("Метку ещё не прикладывали").foregroundStyle(.secondary) }
                    ForEach(d.scans, id: \.self) { s in
                        HStack {
                            Text(Self.resultName(s.result)).font(.subheadline)
                            Spacer()
                            Text(Date(timeIntervalSince1970: s.at / 1000).formatted(date: .numeric, time: .shortened)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                }
            } else {
                ForEach(0..<6, id: \.self) { _ in Text("Загрузка данных метки").redacted(reason: .placeholder) }
            }
        }
        .navigationTitle("Метка")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(isPresented: $replacing) {
            if let t = data?.tag {
                NFCWriteSheet(replace: t, onDone: { Task { await load(); onChange() } })
            }
        }
        .task { await load() }
        .refreshable { await load() }
    }

    private func row(_ k: String, _ v: String, mono: Bool = false, color: Color? = nil) -> some View {
        HStack {
            Text(k).foregroundStyle(.secondary)
            Spacer()
            Text(v).font(mono ? .body.monospaced() : .body).foregroundStyle(color ?? .primary).multilineTextAlignment(.trailing)
                .textSelection(.enabled)
        }
    }

    private func load() async { data = try? await API.call("/admin/nfc/tags/\(tagId)") }

    private func act(_ action: String, _ done: String) {
        busy = true
        Task {
            defer { busy = false }
            do {
                let _: One = try await API.call("/admin/nfc/tags/\(tagId)", method: "PATCH", body: ["action": action])
                Haptic.success()
                OxAlert.show(icon: "checkmark.circle.fill", title: done)
                await load()
                onChange()
            } catch { OxAlert.error(error.localizedDescription); Haptic.error() }
        }
    }

    static func actionName(_ a: String) -> String {
        ["bind": "Привязана", "replace": "Привязана взамен старой", "replaced": "Заменена новой меткой", "block": "Заблокирована",
         "activate": "Активирована", "unbind": "Отвязана", "label": "Изменена подпись"][a] ?? a
    }
    static func resultName(_ r: String) -> String {
        ["in": "Вход", "out": "Выход", "debounce": "Повторное касание", "blocked": "Отказ: заблокирована", "unbound": "Отказ: отвязана",
         "pending": "Отказ: не дописана", "forged": "Отказ: подделка", "clone": "Отказ: копия", "replay": "Отказ: повтор",
         "foreign": "Отказ: чужая метка", "need_club": "Выбор клуба", "need_uid": "Без UID", "unknown": "Неизвестная"][r] ?? r
    }
}

// MARK: - Запись метки

struct NFCWriteSheet: View {
    var replace: NFCTagItem? = nil
    var onDone: () -> Void = {}

    struct UserHit: Decodable, Identifiable, Hashable {
        struct T: Decodable, Hashable { let id: Int; let uid: String? }
        let id: Int; let name: String; let username: String?; let photo: String?; let tag: T?
    }
    struct ClubHit: Decodable, Identifiable, Hashable {
        let id: Int; let name: String; let kindTitle: String?; let tag: UserHit.T?
    }
    private struct Users: Decodable { let items: [UserHit] }
    private struct Clubs: Decodable { let items: [ClubHit] }
    private struct Prep: Decodable { let tag: NFCTagItem; let writeUrl: String?; let secure: Bool? }
    private struct One: Decodable { let tag: NFCTagItem }

    @Environment(\.dismiss) private var dismiss
    @State private var kind = "user"
    @State private var query = ""
    @State private var users: [UserHit] = []
    @State private var clubs: [ClubHit] = []
    @State private var user: UserHit?
    @State private var club: ClubHit?
    @State private var label = ""
    @State private var nfc = OxNFC()
    @State private var state: WState = .form

    enum WState: Equatable { case form, waiting, done(String, secure: Bool), failed(String) }

    private var replaceId: Int? {
        if let replace { return replace.id }
        return kind == "user" ? user?.tag?.id : club?.tag?.id
    }
    private var ready: Bool { kind == "user" ? user != nil : club != nil }

    var body: some View {
        NavigationStack {
            Form {
                switch state {
                case .done(let text, let secure):
                    Section {
                        VStack(spacing: 12) {
                            Image(systemName: secure ? "checkmark.shield.fill" : "checkmark.circle.fill")
                                .font(.system(size: 54)).foregroundStyle(Color.lime)
                                .symbolEffect(.bounce, value: state)
                            Text("Метка записана").font(.title3.bold())
                            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity).padding(.vertical, 16)
                    }
                    Section {
                        Button("Готово") { dismiss() }.frame(maxWidth: .infinity)
                        Button("Записать ещё одну") { reset() }.frame(maxWidth: .infinity)
                    }
                default:
                    formBody
                }
            }
            .navigationTitle(replace == nil ? "Записать NFC" : "Заменить метку")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) { Button("Закрыть") { dismiss() } }
            }
            .task {
                if let r = replace {
                    kind = r.kind
                    if let u = r.user { user = UserHit(id: u.id, name: u.name, username: nil, photo: u.photo, tag: .init(id: r.id, uid: r.uid)) }
                    if let c = r.club { club = ClubHit(id: c.id, name: c.name, kindTitle: nil, tag: .init(id: r.id, uid: r.uid)) }
                }
                if let c: Clubs = try? await API.call("/admin/nfc/clubs") { clubs = c.items }
            }
            .task(id: query) {
                guard replace == nil, kind == "user", !query.trimmingCharacters(in: .whitespaces).isEmpty else { users = []; return }
                try? await Task.sleep(for: .milliseconds(300))
                if let r: Users = try? await API.call("/admin/nfc/users", query: ["q": query]) { users = r.items }
            }
        }
    }

    @ViewBuilder private var formBody: some View {
        if replace == nil {
            Section {
                Picker("Кому", selection: $kind) {
                    Text("Человеку").tag("user")
                    Text("Залу").tag("gym")
                }
                .pickerStyle(.segmented)
            } footer: {
                Text(kind == "user" ? "Личная метка (брелок, наклейка): человек прикладывает её к своему iPhone, или сотрудник клуба — к своему."
                                    : "Одна универсальная метка на зал: каждый пришедший прикладывает к ней свой iPhone. Посещение записывается и человеку, и в учёт зала.")
            }
        }
        if kind == "user" {
            Section("Пользователь") {
                if let u = user {
                    HStack(spacing: 12) {
                        Avatar(url: API.media(u.photo), name: u.name, size: 40)
                        VStack(alignment: .leading) {
                            Text(u.name).font(.headline)
                            Text("ID \(u.id)" + (u.username.map { " · @" + $0 } ?? "")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if replace == nil { Button("Изменить") { user = nil } .font(.caption) }
                    }
                    if replace == nil, let t = u.tag {
                        Label("У человека уже есть метка \(t.uid ?? "") — новая заменит её", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.orange)
                    }
                } else {
                    TextField("Имя, ID или @username", text: $query)
                        .textInputAutocapitalization(.never).autocorrectionDisabled()
                    ForEach(users) { u in
                        Button {
                            withAnimation(.snappy) { user = u; query = "" }
                        } label: {
                            HStack(spacing: 12) {
                                Avatar(url: API.media(u.photo), name: u.name, size: 36)
                                VStack(alignment: .leading) {
                                    Text(u.name).foregroundStyle(.primary)
                                    Text("ID \(u.id)" + (u.username.map { " · @" + $0 } ?? "")).font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if u.tag != nil { Image(systemName: "wave.3.right").foregroundStyle(.secondary) }
                            }
                        }
                    }
                }
            }
        } else {
            Section("Зал") {
                if replace != nil, let c = club {
                    Text(c.name)
                } else {
                    Picker("Зал", selection: $club) {
                        Text("Выберите").tag(ClubHit?.none)
                        ForEach(clubs) { c in Text(c.name + (c.tag != nil ? " · есть метка" : "")).tag(ClubHit?.some(c)) }
                    }
                    if let t = club?.tag {
                        Label("У зала уже есть метка \(t.uid ?? "") — новая заменит её. У зала одна универсальная метка.", systemImage: "arrow.triangle.2.circlepath")
                            .font(.caption).foregroundStyle(.orange)
                    }
                }
            }
        }
        Section {
            TextField("Подпись (необязательно), например «Брелок №12»", text: $label)
        }
        Section {
            Button {
                write()
            } label: {
                HStack {
                    Spacer()
                    if state == .waiting { ProgressView().tint(Color.onLime) } else { Label("Записать NFC", systemImage: "wave.3.right") }
                    Spacer()
                }
                .font(.headline)
            }
            .listRowBackground(ready ? Color.lime : Color.oxCard2)
            .foregroundStyle(ready ? Color.onLime : .secondary)
            .disabled(!ready || state == .waiting)
        } footer: {
            VStack(alignment: .leading, spacing: 6) {
                if case .failed(let e) = state { Text(e).foregroundStyle(.orange) }
                Text("Обычная метка (NTAG 213/215/216): OXION запишет на неё подписанную ссылку и запомнит UID. Защищённая NTAG 424 DNA с настроенным SUN (SDM): запись не нужна — сервер проверит подпись метки и привяжет её.")
            }
        }
    }

    private func reset() {
        state = .form; label = ""
        if replace == nil { user = nil; club = nil }
    }

    private func write() {
        guard OxNFC.available else { state = .failed(OxNFCError.unsupported.errorDescription ?? ""); return }
        state = .waiting
        let base: [String: Any] = {
            var b: [String: Any] = ["kind": kind]
            if kind == "user", let u = user { b["user_id"] = u.id } else if let c = club { b["club_id"] = c.id }
            if let r = replaceId { b["replace_id"] = r }
            if !label.isEmpty { b["label"] = label }
            return b
        }()
        let rid = replaceId
        Task {
            var outcome: (String, Bool)?
            do {
                _ = try await nfc.run(prompt: "Приложите метку, которую нужно записать") { read in
                    var body = base
                    body["uid"] = read.uid
                    body["records"] = read.records
                    let p: Prep = try await API.call("/admin/nfc/prepare", method: "POST", body: body)
                    if let link = p.writeUrl {
                        return .write(link) { again in
                            var c: [String: Any] = ["uid": again.uid]
                            if let rid { c["replace_id"] = rid }
                            let one: One = try await API.call("/admin/nfc/tags/\(p.tag.id)/confirm", method: "POST", body: c)
                            outcome = ("\(one.tag.title) · UID \(one.tag.uid ?? "")", false)
                            return "Метка записана"
                        }
                    }
                    outcome = ("\(p.tag.title) · UID \(p.tag.uid ?? "") · подпись NTAG 424 проверена", true)
                    return .finish("Защищённая метка привязана")
                }
                if let o = outcome {
                    withAnimation(.spring) { state = .done(o.0, secure: o.1) }
                    Haptic.success()
                    onDone()
                } else { state = .form }
            } catch OxNFCError.cancelled {
                state = .form
            } catch {
                state = .failed((error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                Haptic.error()
            }
        }
    }
}
