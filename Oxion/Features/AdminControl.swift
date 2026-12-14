import SwiftUI

// MARK: - Центр управления OXION (администратор платформы)
// Сервер проверяет права сам (needAdmin) — экран лишь показывает данные и кнопки.

struct AdminControlView: View {
    struct Overview: Decodable {
        let users: Int; let newDay: Int; let newWeek: Int; let online: Int; let activeDay: Int; let banned: Int; let premium: Int
        let channels: Int; let groups: Int; let verified: Int; let messagesDay: Int; let postsDay: Int; let reportsOpen: Int
    }
    @State private var o: Overview?
    @State private var error: String?

    var body: some View {
        List {
            Section {
                if let o {
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                        tile("Пользователи", o.users, "person.3.fill", .lime)
                        tile("Сейчас онлайн", o.online, "dot.radiowaves.left.and.right", Color(hex: 0x34C759))
                        tile("За сутки", o.activeDay, "sun.max.fill", Color(hex: 0xF0A030))
                        tile("Новые 24ч", o.newDay, "person.badge.plus", Color(hex: 0x0A84FF))
                        tile("Новые 7д", o.newWeek, "calendar", Color(hex: 0x0A84FF))
                        tile("Premium", o.premium, "crown.fill", Color(hex: 0xFFC53D))
                        tile("Каналы", o.channels, "megaphone.fill", Color(hex: 0x8E7CFF))
                        tile("Группы", o.groups, "person.2.fill", Color(hex: 0x8E7CFF))
                        tile("С галочкой", o.verified, "checkmark.seal.fill", Color(hex: 0x2F9BFF))
                        tile("Сообщ. 24ч", o.messagesDay, "bubble.left.fill", Color(hex: 0x3FD6C9))
                        tile("Посты 24ч", o.postsDay, "square.text.square.fill", Color(hex: 0x3FD6C9))
                        tile("Жалобы", o.reportsOpen, "exclamationmark.bubble.fill", Color(hex: 0xFF5A4E))
                    }
                    .listRowInsets(EdgeInsets(top: 8, leading: 8, bottom: 8, trailing: 8))
                    .listRowBackground(Color.clear)
                } else if let error {
                    Text(error).foregroundStyle(.orange)
                } else {
                    ForEach(0..<2, id: \.self) { _ in Text("Загрузка показателей платформы").redacted(reason: .placeholder) }
                }
            } header: { Text("Обзор") }

            Section("Управление") {
                link("Пользователи", "Поиск, блокировка, выход со всех устройств, Premium, отметка", "person.crop.circle.badge.exclamationmark", Color(hex: 0x0A84FF)) { AdminUsersView() }
                link("Каналы и группы", "Галочки, блокировка, удаление", "megaphone.fill", Color(hex: 0x8E7CFF)) { AdminChatsView() }
                link("Объявление в приложении", "Баннер для всех пользователей", "megaphone.and.waveform", .lime) { AdminNoticeView() }
                link("Жалобы", "Разбор за 24 часа", "exclamationmark.bubble.fill", Color(hex: 0xFF5A4E)) { AdminReportsView() }
                link("Коллекционные имена и монеты", "Выдать имя, начислить монеты", "at.circle.fill", .lime) { AdminCollectiblesView() }
                link("Журнал действий", "Кто, что и когда сделал", "list.bullet.rectangle.portrait", .gray) { AdminLogView() }
            }
            Section("Инструменты") {
                link("NFC Manager", "Метки, залы, посещения", "wave.3.right.circle.fill", Color(hex: 0x3FD6C9)) { NFCManagerView() }
                link("QR-коды", "Генератор и статистика", "qrcode", .lime) { QRAdminView() }
                link("Магазины на карте", "Точки спортпита и залов", "map.fill", Color(hex: 0x34C759)) { MapPlacesAdminView() }
            }
        }
        .navigationTitle("Центр управления")
        .refreshable { await load() }
        .task { await load() }
    }

    private func tile(_ t: String, _ v: Int, _ icon: String, _ c: Color) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Image(systemName: icon).font(.caption).foregroundStyle(c)
            Text(v.formatted()).font(.system(size: 18, weight: .bold, design: .rounded)).lineLimit(1).minimumScaleFactor(0.6)
            Text(t).font(.caption2).foregroundStyle(.secondary).lineLimit(1).minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(10)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }

    private func link<D: View>(_ t: String, _ sub: String, _ icon: String, _ c: Color, _ dest: @escaping () -> D) -> some View {
        NavigationLink { dest() } label: {
            HStack(spacing: 12) {
                OxRowIcon(icon: icon, tint: c)
                VStack(alignment: .leading, spacing: 1) {
                    Text(t)
                    Text(sub).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                }
            }
        }
    }

    private func load() async {
        do { o = try await API.call("/admin/ctl/overview"); error = nil } catch { self.error = error.localizedDescription }
    }
}

// MARK: - Пользователи

struct AdminUsersView: View {
    struct U: Decodable, Identifiable, Hashable {
        let id: Int; let name: String; let username: String?; let photo: String?; let banned: Bool; let premium: Bool
        let createdAt: Double?; let lastSeen: Double?; let official: OxOfficial?; let `protected`: Bool?
        static func == (a: U, b: U) -> Bool { a.id == b.id && a.banned == b.banned && a.premium == b.premium }
        func hash(into h: inout Hasher) { h.combine(id) }
    }
    private struct R: Decodable { let items: [U] }
    @State private var q = ""
    @State private var filter = ""
    @State private var items: [U] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                Picker("Фильтр", selection: $filter) {
                    Text("Все").tag("")
                    Text("Онлайн").tag("online")
                    Text("Новые").tag("new")
                    Text("Premium").tag("premium")
                    Text("Блок").tag("banned")
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
            }
            if !loaded {
                ForEach(0..<6, id: \.self) { _ in HStack { Circle().frame(width: 40, height: 40); Text("Имя пользователя") }.redacted(reason: .placeholder) }
            } else if items.isEmpty {
                ContentUnavailableView("Никого не нашлось", systemImage: "person.slash")
            }
            ForEach(items) { u in
                NavigationLink { AdminUserDetail(id: u.id) } label: {
                    HStack(spacing: 12) {
                        Avatar(url: API.media(u.photo), name: u.name, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            HStack(spacing: 4) {
                                if u.official != nil { OxionSeal(size: 14) }
                                Text(u.name).font(.body.weight(.semibold)).lineLimit(1)
                                if u.premium { Image(systemName: "crown.fill").font(.caption2).foregroundStyle(Color(hex: 0xFFC53D)) }
                            }
                            Text("ID \(u.id)" + (u.username.map { " · @" + $0 } ?? "") + " · " + PeerStatus.text(u.lastSeen))
                                .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer()
                        if u.banned {
                            Text("блок").font(.caption2.bold()).foregroundStyle(.red)
                                .padding(.horizontal, 7).padding(.vertical, 3).background(.red.opacity(0.15), in: Capsule())
                        }
                    }
                }
            }
        }
        .navigationTitle("Пользователи")
        .searchable(text: $q, prompt: "Имя, @username или ID")
        .task(id: "\(q)|\(filter)") {
            if !q.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
            var p: [String: String] = [:]
            if !q.isEmpty { p["q"] = q }
            if !filter.isEmpty { p["filter"] = filter }
            if let r: R = try? await API.call("/admin/ctl/users", query: p) { withAnimation(.snappy) { items = r.items } }
            loaded = true
        }
    }
}

struct AdminUserDetail: View {
    let id: Int
    struct Stats: Decodable { let posts: Int; let messages: Int; let sessions: Int; let workouts: Int; let channels: Int; let reports: Int }
    struct LogItem: Decodable, Hashable { let action: String; let at: Double; let by: String?; let note: String? }
    struct D: Decodable {
        let id: Int; let name: String; let username: String?; let photo: String?; let banned: Bool; let banReason: String?
        let premiumUntil: Double?; let createdAt: Double?; let lastSeen: Double?; let city: String?; let official: OxOfficial?; let `protected`: Bool?
        let stats: Stats; let log: [LogItem]
    }
    @State private var d: D?
    @State private var busy = false

    var body: some View {
        List {
            if let d {
                Section {
                    HStack(spacing: 14) {
                        Avatar(url: API.media(d.photo), name: d.name, size: 64)
                        VStack(alignment: .leading, spacing: 3) {
                            Text(d.name).font(.title3.bold())
                            Text("ID \(d.id)" + (d.username.map { " · @" + $0 } ?? "")).font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                            if d.banned { Label("Заблокирован" + (d.banReason.map { ": " + $0 } ?? ""), systemImage: "nosign").font(.caption.bold()).foregroundStyle(.red) }
                        }
                        Spacer()
                        OfficialAdminMenu(userId: d.id, current: d.official) { _ in Task { await load() } }
                    }
                    .listRowBackground(Color.clear)
                }
                Section("Сведения") {
                    row("В OXION с", d.createdAt.map { Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .omitted) } ?? "—")
                    row("Был(а) в сети", PeerStatus.text(d.lastSeen))
                    if let c = d.city { row("Город", c) }
                    row("Premium", d.premiumUntil.map { "до " + Date(timeIntervalSince1970: $0 / 1000).formatted(date: .abbreviated, time: .omitted) } ?? "нет")
                    row("Публикации · сообщения", "\(d.stats.posts) · \(d.stats.messages)")
                    row("Тренировки", "\(d.stats.workouts)")
                    row("Свои каналы и группы", "\(d.stats.channels)")
                    row("Активные входы", "\(d.stats.sessions)")
                    row("Жалобы на человека", "\(d.stats.reports)")
                }
                Section("Действия") {
                    Menu {
                        ForEach([7, 30, 90, 365], id: \.self) { days in
                            Button("\(days) дней") { act("premium", days: days, done: "Premium выдан на \(days) дн.") }
                        }
                        if d.premiumUntil != nil {
                            Button("Снять Premium", role: .destructive) { act("unpremium", done: "Premium снят") }
                        }
                    } label: { Label("Premium", systemImage: "crown.fill") }
                    if d.protected != true {
                        Button { ask("logout", "Выйти со всех устройств?", "Человеку придётся войти заново.", done: "Сессии завершены") } label: {
                            Label("Выйти со всех устройств", systemImage: "iphone.slash")
                        }
                        if d.banned {
                            Button { act("unban", done: "Пользователь разблокирован") } label: { Label("Разблокировать", systemImage: "checkmark.circle") }
                        } else {
                            Button(role: .destructive) { ask("ban", "Заблокировать \(d.name)?", "Он выйдет со всех устройств и не сможет войти. Можно разблокировать позже.", done: "Заблокирован", destructive: true) } label: {
                                Label("Заблокировать", systemImage: "nosign")
                            }
                        }
                    } else {
                        Text("Владельца OXION нельзя заблокировать").foregroundStyle(.secondary)
                    }
                }
                .disabled(busy)
                if !d.log.isEmpty {
                    Section("Журнал") {
                        ForEach(d.log, id: \.self) { l in
                            VStack(alignment: .leading, spacing: 2) {
                                Text(AdminLogView.name(l.action) + (l.note.map { " · " + $0 } ?? "")).font(.subheadline)
                                Text(Date(timeIntervalSince1970: l.at / 1000).formatted(date: .abbreviated, time: .shortened) + (l.by.map { " · " + $0 } ?? ""))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            } else {
                ForEach(0..<6, id: \.self) { _ in Text("Загрузка карточки").redacted(reason: .placeholder) }
            }
        }
        .navigationTitle("Пользователь")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func row(_ k: String, _ v: String) -> some View {
        HStack { Text(k).foregroundStyle(.secondary); Spacer(); Text(v).multilineTextAlignment(.trailing) }
    }
    private func load() async { d = try? await API.call("/admin/ctl/users/\(id)") }
    private func ask(_ action: String, _ title: String, _ msg: String, done: String, destructive: Bool = false) {
        OxAlert.confirm(icon: destructive ? "nosign" : "questionmark.circle.fill", title: title, message: msg, action: ["logout": "Завершить сессии", "ban": "Заблокировать"][action] ?? "Выполнить", destructive: destructive) {
            act(action, done: done)
        }
    }
    private func act(_ action: String, days: Int? = nil, done: String) {
        busy = true
        Task {
            defer { busy = false }
            var b: [String: Any] = ["action": action]
            if let days { b["days"] = days }
            do {
                let _: OK = try await API.call("/admin/ctl/users/\(id)", method: "POST", body: b)
                Haptic.success()
                OxAlert.show(icon: "checkmark.circle.fill", title: done)
                await load()
            } catch { OxAlert.error(error.localizedDescription); Haptic.error() }
        }
    }
}

// MARK: - Каналы и группы

struct AdminChatsView: View {
    struct C: Decodable, Identifiable, Hashable {
        struct O: Decodable, Hashable { let id: Int; let name: String }
        let id: Int; let kind: String; let title: String?; let photo: String?; let `public`: Bool; let verified: Bool; let blocked: Bool
        let members: Int; let createdAt: Double?; let lastMsgAt: Double?; let owner: O?
    }
    private struct R: Decodable { let items: [C] }
    @State private var q = ""
    @State private var kind = ""
    @State private var filter = ""
    @State private var items: [C] = []
    @State private var loaded = false

    var body: some View {
        List {
            Section {
                Picker("Тип", selection: $kind) {
                    Text("Все").tag("")
                    Text("Каналы").tag("channel")
                    Text("Группы").tag("group")
                }
                .pickerStyle(.segmented)
                Picker("Показать", selection: $filter) {
                    Text("Все").tag("")
                    Text("С галочкой").tag("verified")
                    Text("Заблокированные").tag("blocked")
                }
            }
            if !loaded {
                ForEach(0..<6, id: \.self) { _ in HStack { Circle().frame(width: 40, height: 40); Text("Название канала") }.redacted(reason: .placeholder) }
            } else if items.isEmpty {
                ContentUnavailableView("Ничего нет", systemImage: "megaphone")
            }
            ForEach(items) { c in
                HStack(spacing: 12) {
                    GroupAvatar(photo: c.photo, title: c.title ?? "?", kind: c.kind, size: 42)
                    VStack(alignment: .leading, spacing: 2) {
                        HStack(spacing: 4) {
                            Image(systemName: c.kind == "channel" ? "megaphone.fill" : "person.2.fill").font(.caption2).foregroundStyle(.secondary)
                            Text(c.title ?? "Без названия").font(.body.weight(.semibold)).lineLimit(1)
                            if c.verified { VerifiedBadge(size: 14) }
                        }
                        Text("\(c.members) уч. · " + (c.owner.map { "владелец \($0.name)" } ?? "без владельца") + (c.public ? " · публичный" : ""))
                            .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    Spacer()
                    if c.blocked {
                        Image(systemName: "nosign").foregroundStyle(.red)
                    }
                }
                .contentShape(Rectangle())
                .contextMenu { actions(c) }
                .swipeActions(edge: .trailing) {
                    Button { act(c, c.verified ? "unverify" : "verify") } label: {
                        Label(c.verified ? "Снять галочку" : "Галочка", systemImage: "checkmark.seal")
                    }
                    .tint(Color(hex: 0x2F9BFF))
                    Button { act(c, c.blocked ? "unblock" : "block") } label: {
                        Label(c.blocked ? "Разблок." : "Блок", systemImage: "nosign")
                    }
                    .tint(c.blocked ? .green : .orange)
                }
            }
        }
        .navigationTitle("Каналы и группы")
        .searchable(text: $q, prompt: "Название или ID")
        .task(id: "\(q)|\(kind)|\(filter)") { await load() }
        .refreshable { await load() }
    }

    @ViewBuilder private func actions(_ c: C) -> some View {
        Button { act(c, c.verified ? "unverify" : "verify") } label: {
            Label(c.verified ? "Снять галочку" : "Выдать галочку", systemImage: "checkmark.seal.fill")
        }
        Button { act(c, c.blocked ? "unblock" : "block") } label: {
            Label(c.blocked ? "Разблокировать" : "Заблокировать", systemImage: "nosign")
        }
        Button(role: .destructive) {
            Task {
                guard await OxAuth.confirm("Удалить «\(c.title ?? "")»") else { return }
                OxAlert.confirm(icon: "trash.fill", title: "Удалить «\(c.title ?? "")» навсегда?", message: "Все сообщения и участники будут стёрты.",
                                action: "Удалить", destructive: true) { act(c, "delete") }
            }
        } label: { Label("Удалить", systemImage: "trash") }
    }

    private func load() async {
        if !q.isEmpty { try? await Task.sleep(for: .milliseconds(300)) }
        var p: [String: String] = [:]
        if !q.isEmpty { p["q"] = q }
        if !kind.isEmpty { p["kind"] = kind }
        if !filter.isEmpty { p["filter"] = filter }
        if let r: R = try? await API.call("/admin/ctl/chats", query: p) { withAnimation(.snappy) { items = r.items } }
        loaded = true
    }

    private func act(_ c: C, _ action: String) {
        Task {
            var b: [String: Any] = ["action": action]
            if action == "delete" { b["confirm"] = c.title ?? "" }
            do {
                let _: OK = try await API.call("/admin/ctl/chats/\(c.id)", method: "POST", body: b)
                Haptic.success()
                await load()
            } catch { OxAlert.error(error.localizedDescription); Haptic.error() }
        }
    }
}

// MARK: - Объявление

struct AdminNoticeView: View {
    private struct N: Decodable { let text: String; let tint: String; let link: String; let active: Bool; let untilAt: Double? }
    private struct R: Decodable { let notice: N? }
    @State private var text = ""
    @State private var tint = "lime"
    @State private var link = ""
    @State private var active = false
    @State private var hours = 0
    @State private var saving = false

    var body: some View {
        Form {
            Section {
                AppNoticeBanner(notice: AppNotice(id: 0, text: text.isEmpty ? "Текст объявления" : text, tint: tint, link: nil), onClose: nil)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color.clear)
            } header: { Text("Предпросмотр") }
            Section {
                TextField("Например: «Технические работы в 23:00 — до 15 минут»", text: $text, axis: .vertical)
                    .lineLimit(2...5)
                Picker("Цвет", selection: $tint) {
                    Text("Лайм").tag("lime"); Text("Синий").tag("blue"); Text("Оранжевый").tag("orange"); Text("Красный").tag("red")
                }
                TextField("Ссылка (необязательно): https://… или oxion://…", text: $link)
                    .textInputAutocapitalization(.never).autocorrectionDisabled().keyboardType(.URL)
                Picker("Показывать", selection: $hours) {
                    Text("Пока не выключу").tag(0); Text("1 час").tag(1); Text("6 часов").tag(6); Text("Сутки").tag(24); Text("Неделю").tag(168)
                }
            }
            Section {
                Toggle("Показывать всем", isOn: $active).tint(Color.lime)
                Button { save() } label: {
                    HStack { Spacer(); if saving { ProgressView() } else { Text("Сохранить").bold() }; Spacer() }
                }
                .disabled(saving || (active && text.trimmingCharacters(in: .whitespaces).isEmpty))
            } footer: {
                Text("Баннер появится вверху списка чатов у всех пользователей. Человек может закрыть его крестиком.")
            }
        }
        .navigationTitle("Объявление")
        .task {
            if let r: R = try? await API.call("/admin/ctl/notice"), let n = r.notice {
                text = n.text; tint = n.tint; link = n.link; active = n.active
            }
        }
    }

    private func save() {
        saving = true
        Task {
            defer { saving = false }
            var b: [String: Any] = ["text": text, "tint": tint, "link": link, "active": active]
            if hours > 0 { b["hours"] = hours }
            do {
                let _: OK = try await API.call("/admin/ctl/notice", method: "POST", body: b)
                Haptic.success()
                OxAlert.show(icon: "checkmark.circle.fill", title: active ? "Объявление включено" : "Объявление выключено")
                await AppNoticeStore.shared.load()
            } catch { OxAlert.error(error.localizedDescription) }
        }
    }
}

// MARK: - Журнал

struct AdminLogView: View {
    struct L: Decodable, Identifiable { let id: Int; let action: String; let target: String?; let note: String?; let at: Double; let by: String? }
    private struct R: Decodable { let items: [L] }
    @State private var items: [L] = []

    var body: some View {
        List(items) { l in
            VStack(alignment: .leading, spacing: 2) {
                Text(Self.name(l.action) + (l.note.map { " · " + $0 } ?? "")).font(.subheadline).lineLimit(2)
                Text([l.by, l.target, Date(timeIntervalSince1970: l.at / 1000).formatted(date: .abbreviated, time: .shortened)].compactMap { $0 }.joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .overlay { if items.isEmpty { ContentUnavailableView("Журнал пуст", systemImage: "list.bullet.rectangle") } }
        .navigationTitle("Журнал действий")
        .task { if let r: R = try? await API.call("/admin/ctl/log") { items = r.items } }
        .refreshable { if let r: R = try? await API.call("/admin/ctl/log") { items = r.items } }
    }

    static func name(_ a: String) -> String {
        ["ban": "Блокировка", "unban": "Разблокировка", "logout": "Выход со всех устройств", "premium": "Выдан Premium", "unpremium": "Снят Premium",
         "verify": "Выдана галочка", "unverify": "Снята галочка", "block": "Блокировка чата", "unblock": "Разблокировка чата", "delete": "Удаление чата",
         "notice_on": "Объявление включено", "notice_off": "Объявление выключено"][a] ?? a
    }
}

// MARK: - Объявление в приложении (для всех)

struct AppNotice: Decodable, Equatable { let id: Double; let text: String; let tint: String; let link: String? }

@MainActor
@Observable
final class AppNoticeStore {
    static let shared = AppNoticeStore()
    var notice: AppNotice?
    private struct R: Decodable { let notice: AppNotice? }
    private var closed: Double { UserDefaults.standard.double(forKey: "ox.notice.closed") }

    func load() async {
        guard let r: R = try? await API.call("/app/notice") else { return }
        withAnimation(.snappy) { notice = (r.notice?.id == closed) ? nil : r.notice }
    }
    func close() {
        if let n = notice { UserDefaults.standard.set(n.id, forKey: "ox.notice.closed") }
        withAnimation(.snappy) { notice = nil }
    }
}

struct AppNoticeBanner: View {
    let notice: AppNotice
    var onClose: (() -> Void)?
    @Environment(\.openURL) private var openURL

    private var color: Color {
        switch notice.tint {
        case "blue": return Color(hex: 0x0A84FF)
        case "orange": return Color(hex: 0xFF9F0A)
        case "red": return Color(hex: 0xFF453A)
        default: return .lime
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "megaphone.fill").foregroundStyle(color)
            Text(notice.text).font(.subheadline).frame(maxWidth: .infinity, alignment: .leading)
            if let onClose {
                Button(action: onClose) {
                    Image(systemName: "xmark").font(.caption.bold()).foregroundStyle(.secondary).frame(width: 28, height: 28).contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Закрыть объявление")
            }
        }
        .padding(12)
        .background(color.opacity(0.14), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(color.opacity(0.35)))
        .contentShape(Rectangle())
        .onTapGesture { if let l = notice.link, let u = URL(string: l) { openURL(u) } }
    }
}
