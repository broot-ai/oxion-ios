import SwiftUI

// MARK: - Профиль собеседника из чата (как в Telegram):
// аватар в шапке переписки «вырастает» в большое фото, назад — сжимается обратно (zoom-переход iOS).

enum PeerStatus {
    /// «в сети» / «был(а) в 21:40» / «был(а) 12 нояб.»
    static func text(_ lastSeen: Double?) -> String {
        guard let ms = lastSeen, ms > 0 else { return "был(а) недавно" }
        let d = Date(timeIntervalSince1970: ms / 1000)
        let ago = Date().timeIntervalSince(d)
        if ago < 300 { return "в сети" }
        if ago < 3600 { return "был(а) \(Int(ago / 60)) мин назад" }
        let f = DateFormatter()
        f.locale = L10n.locale
        f.dateFormat = Calendar.current.isDateInToday(d) ? "в HH:mm" : "d MMM в HH:mm"
        return "был(а) " + f.string(from: d)
    }
    static func online(_ lastSeen: Double?) -> Bool {
        guard let ms = lastSeen else { return false }
        return Date().timeIntervalSince1970 - ms / 1000 < 300
    }
}

struct ChatPeerProfileView: View {
    let peer: Peer
    let chatId: Int
    let messages: [Message]
    let shielded: Bool
    let shieldLockedByPeer: Bool
    var onCall: (Bool) -> Void
    var onToggleShield: () -> Void

    @Environment(ChatsStore.self) private var chats
    @State private var user: FUser?
    @State private var posts: [FeedItem] = []
    @State private var tab = 0
    @State private var searching = false
    @State private var query = ""
    /// прокрутка: >0 — листаем вниз, <0 — оттянули вниз
    @State private var offset: CGFloat = 0
    /// фото на всю ширину (оттянули вниз или нажали на аватар)
    @State private var expanded = false
    @Namespace private var ns

    private var chatItem: ChatItem? { chats.items.first { $0.id == chatId } }
    private var photos: [String] { messages.compactMap { $0.deleted == true ? nil : $0.photo } }

    // цвет профиля, как в Telegram
    private var base: Color { ProfileColor.color(user?.color) }
    private var light: Bool { ProfileColor.isLight(user?.color) }
    private var fg: Color { light ? Color(hex: 0x14180C) : .white }
    private var hint: Color { fg.opacity(0.62) }
    private var card: Color { light ? Color.white.opacity(0.38) : Color.black.opacity(0.16) }
    private var accent: Color { light ? Color(hex: 0x2F5A00) : Color.lime }
    /// 0 — шапка целиком, 1 — аватар «утёк» в Dynamic Island
    private var collapse: CGFloat { min(1, max(0, offset / 120)) }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                actions.padding(.top, 18)
                info.padding(.top, 14)
                tabs.padding(.top, 18)
                tabContent.padding(.top, 10)
            }
            .padding(.bottom, 40)
        }
        .onScrollGeometryChange(for: CGFloat.self, of: { $0.contentOffset.y + $0.contentInsets.top }) { _, v in
            offset = v
            if v < -80 && !expanded && photoURL != nil {
                Haptic.tap(.soft)
                withAnimation(.spring(duration: 0.5, bounce: 0.2)) { expanded = true }
            } else if v > 60 && expanded {
                withAnimation(.spring(duration: 0.45, bounce: 0.15)) { expanded = false }
            }
        }
        .ignoresSafeArea(edges: .top)
        .background(background)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbar {
            ToolbarItem(placement: .principal) {
                VStack(spacing: 0) {
                    Text(peer.name ?? "Пользователь").font(.headline).foregroundStyle(fg)
                    Text(PeerStatus.text(peer.lastSeen)).font(.caption2).foregroundStyle(hint)
                }
                .opacity(expanded ? 0 : Double(max(0, min(1, (offset - 150) / 40))))
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .sheet(isPresented: $searching) { searchSheet }
        .task { await load() }
    }

    private var photoURL: URL? { API.media(peer.photo ?? user?.photo) }

    private var background: some View {
        ZStack {
            base
            RadialGradient(colors: [.white.opacity(light ? 0.35 : 0.22), .clear], center: UnitPoint(x: 0.5, y: 0.08), startRadius: 10, endRadius: 320)
            LinearGradient(colors: [.clear, .black.opacity(light ? 0.06 : 0.22)], startPoint: .top, endPoint: .bottom)
        }
        .ignoresSafeArea()
    }

    // MARK: шапка: круглый аватар по центру → при прокрутке «утекает» в Dynamic Island

    @ViewBuilder private var header: some View {
        if expanded, let u = photoURL {
            ZStack(alignment: .bottom) {
                RemoteImage(url: u)
                    .matchedGeometryEffect(id: "ava", in: ns)
                    .frame(maxWidth: .infinity)
                    .frame(height: 460)
                    .clipped()
                    .visualEffect { c, proxy in
                        let y = proxy.frame(in: .scrollView(axis: .vertical)).minY
                        return c.scaleEffect(y > 0 ? 1 + y / 460 : 1, anchor: .bottom)
                    }
                LinearGradient(colors: [.clear, base], startPoint: .top, endPoint: .bottom)
                    .frame(height: 200)
                    .allowsHitTesting(false)
                nameBlock.padding(.bottom, 16)
            }
            .frame(height: 460)
            .contentShape(Rectangle())
            .onTapGesture { withAnimation(.spring(duration: 0.45, bounce: 0.15)) { expanded = false } }
        } else {
            VStack(spacing: 10) {
                Color.clear.frame(height: 96)
                avatar
                    .frame(width: 104, height: 104)
                    .onTapGesture {
                        guard photoURL != nil else { return }
                        Haptic.tap(.soft)
                        withAnimation(.spring(duration: 0.5, bounce: 0.2)) { expanded = true }
                    }
                nameBlock
                    .opacity(Double(1 - max(0, min(1, (offset - 60) / 80))))
            }
            .frame(maxWidth: .infinity)
        }
    }

    private var avatar: some View {
        let p = collapse
        return ZStack {
            if let u = photoURL {
                RemoteImage(url: u).matchedGeometryEffect(id: "ava", in: ns)
            } else {
                ZStack {
                    LinearGradient(colors: [fg.opacity(0.25), fg.opacity(0.1)], startPoint: .top, endPoint: .bottom)
                    Text(String((peer.name ?? "?").prefix(1)).uppercased())
                        .font(.system(size: 46, weight: .heavy)).foregroundStyle(fg)
                }
            }
            // ближе к острову — темнеет и сливается с ним
            Color.black.opacity(Double(max(0, (p - 0.35) / 0.65)))
        }
        .clipShape(Circle())
        .overlay(Circle().stroke(.white.opacity(0.25 * (1 - p)), lineWidth: 2))
        .blur(radius: p * 5)
        .scaleEffect(1 - 0.72 * p, anchor: .top)
        .offset(y: -p * 22 + (offset < 0 ? offset * 0.25 : 0))
        .opacity(Double(1 - max(0, min(1, (offset - 120) / 30))))
    }

    private var nameBlock: some View {
        VStack(spacing: 4) {
            HStack(spacing: 6) {
                Text(peer.name ?? "Пользователь").font(.system(size: 27, weight: .bold)).lineLimit(1)
                if let o = user?.official {
                    OxionSealButton(official: o, userId: peer.id, name: peer.name ?? "", photo: peer.photo)
                } else if peer.trainer == true || user?.trainer == true {
                    Image(systemName: "checkmark.seal.fill").foregroundStyle(expanded ? Color.lime : accent)
                }
            }
            Text(PeerStatus.text(peer.lastSeen)).font(.subheadline)
                .foregroundStyle(PeerStatus.online(peer.lastSeen) ? (expanded ? Color.lime : accent) : (expanded ? Color.white.opacity(0.8) : hint))
        }
        .foregroundStyle(expanded ? Color.white : fg)
        .shadow(color: expanded ? .black.opacity(0.4) : .clear, radius: 6)
        .frame(maxWidth: .infinity)
    }

    // MARK: кнопки как в Telegram

    private var actions: some View {
        HStack(spacing: 8) {
            action("phone.fill", "звонок") { onCall(false) }
            action("video.fill", "видео") { onCall(true) }
            action(chatItem?.muted == true ? "bell.slash.fill" : "bell.fill", chatItem?.muted == true ? "без звука" : "звук") {
                if let c = chatItem { Task { await chats.setMuted(c, c.muted != true) } }
            }
            action("magnifyingglass", "поиск") { searching = true }
            Menu {
                Button { onToggleShield() } label: {
                    Label(shielded ? "Выключить защиту от снимков" : "Защитить от снимков экрана", systemImage: shielded ? "lock.open" : "lock.shield")
                }
                .disabled(shielded && shieldLockedByPeer)
                if let c = chatItem {
                    Button { Task { await chats.setPinned(c, c.pinned != true) } } label: {
                        Label(c.pinned == true ? "Открепить чат" : "Закрепить чат", systemImage: c.pinned == true ? "pin.slash" : "pin")
                    }
                    Button { Task { await chats.setArchived(c, c.archived != true) } } label: {
                        Label(c.archived == true ? "Вернуть из архива" : "В архив", systemImage: "archivebox")
                    }
                }
                NavigationLink { UserProfileView(userId: peer.id) } label: {
                    Label("Профиль в ленте", systemImage: "person.crop.circle")
                }
                if peer.group == nil {
                    Button(role: .destructive) { ReportFlow.present(.user, id: peer.id, name: peer.name) } label: {
                        Label("Пожаловаться", systemImage: "exclamationmark.bubble")
                    }
                }
            } label: {
                actionLabel("ellipsis", "ещё")
            }
        }
        .padding(.horizontal, 12)
    }

    private func action(_ icon: String, _ title: String, _ run: @escaping () -> Void) -> some View {
        Button { OxHaptics.play(.select); run() } label: { actionLabel(icon, title) }
            .buttonStyle(.plain)
    }

    private func actionLabel(_ icon: String, _ title: String) -> some View {
        VStack(spacing: 5) {
            Image(systemName: icon).font(.system(size: 19, weight: .semibold))
            Text(title).font(.caption2.weight(.semibold))
        }
        .foregroundStyle(fg)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 11)
        .background(card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
    }

    // MARK: данные

    private var info: some View {
        let rows = infoRows
        return VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.offset) { i, r in
                infoRow(r.0, r.1, accent: r.2)
                if i < rows.count - 1 { Rectangle().fill(fg.opacity(0.12)).frame(height: 0.5).padding(.leading, 16) }
            }
        }
        .background(card, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .padding(.horizontal, 12)
    }

    private var infoRows: [(String, String, Bool)] {
        var r: [(String, String, Bool)] = []
        if let n = user?.username, !n.isEmpty { r.append(("имя пользователя", "@" + n, false)) }
        if peer.trainer == true || user?.trainer == true { r.append(("роль", "Тренер OXION", true)) }
        if let c = user?.city, !c.isEmpty { r.append(("город", c, false)) }
        if let b = user?.bio, !b.isEmpty { r.append(("о себе", b, false)) }
        if let u = user {
            let posts = u.posts ?? 0, fol = u.followers ?? 0
            var t = "\(posts) " + RU.plural(posts, "публикация", "публикации", "публикаций")
            t += " · \(fol) " + RU.plural(fol, "подписчик", "подписчика", "подписчиков")
            if let w = u.monthWorkouts, w > 0 { t += " · \(w) трен. за месяц" }
            r.append(("в OXION", t, false))
        }
        if shielded {
            r.append(("переписка", shieldLockedByPeer ? "Собеседник включил защиту от снимков" : "Защищена от снимков экрана", true))
        }
        return r
    }

    private func infoRow(_ label: String, _ value: String, accent isAccent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.subheadline).foregroundStyle(hint)
            Text(value).font(.body).foregroundStyle(isAccent ? accent : fg)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16).padding(.vertical, 10)
    }

    // MARK: вкладки

    private var tabs: some View {
        HStack(spacing: 6) {
            ForEach(Array(["Публикации", "Медиа"].enumerated()), id: \.offset) { i, t in
                Button { withAnimation(.snappy) { tab = i } } label: {
                    Text(t).font(.subheadline.bold())
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .foregroundStyle(fg)
                        .background(tab == i ? card : Color.clear, in: Capsule())
                        .overlay(Capsule().stroke(fg.opacity(tab == i ? 0 : 0.15), lineWidth: 1))
                }
                .buttonStyle(.plain)
            }
            Spacer()
        }
        .padding(.horizontal, 12)
    }

    @ViewBuilder
    private var tabContent: some View {
        if tab == 0 {
            if posts.isEmpty {
                Text("Публикаций пока нет").foregroundStyle(hint).padding(.top, 30)
            } else {
                VStack(spacing: 10) {
                    ForEach(posts) { it in
                        NavigationLink { PostDetailView(postId: it.post.chainOf ?? it.post.id) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                if let t = it.post.text, !t.isEmpty {
                                    Text(t).font(.subheadline).foregroundStyle(fg).multilineTextAlignment(.leading).lineLimit(5)
                                }
                                if let p = it.post.photos?.first, let u = API.media(p) {
                                    RemoteImage(url: u).frame(height: 180).frame(maxWidth: .infinity)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                HStack(spacing: 14) {
                                    Label("\(it.post.likes ?? 0)", systemImage: "heart")
                                    Label("\(it.post.replies ?? 0)", systemImage: "bubble.right")
                                }
                                .font(.caption).foregroundStyle(hint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .background(card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
        } else {
            if photos.isEmpty {
                Text("Фото из переписки появятся здесь").foregroundStyle(hint).padding(.top, 30)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 2), count: 3), spacing: 2) {
                    ForEach(photos.reversed(), id: \.self) { p in
                        RemoteImage(url: API.media(p))
                            .aspectRatio(1, contentMode: .fill)
                            .frame(minWidth: 0, maxWidth: .infinity)
                            .clipped()
                    }
                }
                .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                .padding(.horizontal, 12)
            }
        }
    }

    // MARK: поиск по переписке

    private var searchSheet: some View {
        NavigationStack {
            List {
                let found = messages.filter { m in
                    !query.isEmpty && (m.text ?? "").localizedCaseInsensitiveContains(query)
                }
                ForEach(found.reversed()) { m in
                    VStack(alignment: .leading, spacing: 3) {
                        Text(m.mine ? "Вы" : (peer.name ?? "Собеседник")).font(.caption.bold()).foregroundStyle(Color.limeInk)
                        Text(verbatim: m.text ?? "").font(.subheadline)
                        Text(ChatTime.short(m.at ?? 0)).font(.caption2).foregroundStyle(Color.oxHint)
                    }
                }
            }
            .overlay {
                if query.isEmpty {
                    ContentUnavailableView("Поиск по переписке", systemImage: "magnifyingglass", description: Text("Введите слово из сообщения"))
                }
            }
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Слово из сообщения")
            .navigationTitle("Поиск")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { searching = false } } }
        }
    }

    private func load() async {
        async let u: FUser? = try? API.call("/feed/users/\(peer.id)")
        async let p: FeedResponse? = try? API.call("/feed/users/\(peer.id)/posts", query: ["tab": "posts"])
        let (uu, pp) = await (u, p)
        user = uu
        posts = pp?.items ?? []
    }
}

// MARK: - Цвет профиля

enum ProfileColor {
    static let lime: UInt32 = 0xB2EE37
    /// палитра как в Telegram; первый — системный лаймовый OXION
    static let palette: [UInt32] = [0xB2EE37, 0x4E9A45, 0x2FA39A, 0x3B7FD9, 0x6A5ACD, 0x9B4FC9, 0xD6508F, 0xD9473B, 0xE57F2E, 0xC9A227, 0x5E6B7A, 0x2A2D33]

    static func value(_ hex: String?) -> UInt32 {
        guard let h = hex, let v = UInt32(h.replacingOccurrences(of: "#", with: ""), radix: 16) else { return lime }
        return v
    }
    static func color(_ hex: String?) -> Color { Color(hex: value(hex)) }
    static func isLight(_ hex: String?) -> Bool {
        let v = value(hex)
        let r = Double((v >> 16) & 0xFF) / 255, g = Double((v >> 8) & 0xFF) / 255, b = Double(v & 0xFF) / 255
        return 0.299 * r + 0.587 * g + 0.114 * b > 0.62
    }
    static func hex(_ v: UInt32) -> String { String(format: "%06X", v) }
}

struct ProfileColorSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var selected: UInt32 = ProfileColor.lime
    @State private var loaded = false
    private struct Resp: Decodable { let color: String? }

    var body: some View {
        let hex = ProfileColor.hex(selected)
        let light = ProfileColor.isLight(hex)
        let fg: Color = light ? Color(hex: 0x14180C) : .white
        List {
            Section {
                VStack(spacing: 10) {
                    Avatar(url: API.media(model.me?.photoUrl), name: model.me?.displayName ?? "", size: 86)
                        .overlay(Circle().stroke(.white.opacity(0.3), lineWidth: 2))
                    Text(model.me?.displayName ?? "Вы").font(.title2.bold()).foregroundStyle(fg)
                    Text("в сети").font(.subheadline).foregroundStyle(fg.opacity(0.65))
                    HStack(spacing: 8) {
                        ForEach(["phone.fill", "bell.fill", "magnifyingglass", "ellipsis"], id: \.self) { i in
                            Image(systemName: i).font(.system(size: 16, weight: .semibold)).foregroundStyle(fg)
                                .frame(maxWidth: .infinity).padding(.vertical, 10)
                                .background(light ? Color.white.opacity(0.38) : Color.black.opacity(0.16), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        }
                    }
                    .padding(.top, 6)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 22).padding(.horizontal, 14)
                .background {
                    ZStack {
                        Color(hex: selected)
                        RadialGradient(colors: [.white.opacity(light ? 0.35 : 0.22), .clear], center: UnitPoint(x: 0.5, y: 0.1), startRadius: 5, endRadius: 220)
                    }
                }
                .listRowInsets(EdgeInsets())
                .animation(.easeInOut(duration: 0.3), value: selected)
            } footer: {
                Text("Так ваш профиль увидят собеседники, когда откроют его из чата.")
            }

            Section("Цвет") {
                LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 12), count: 6), spacing: 14) {
                    ForEach(ProfileColor.palette, id: \.self) { c in
                        Button {
                            Haptic.tap(.soft)
                            selected = c
                            save(c)
                        } label: {
                            ZStack {
                                Circle().fill(Color(hex: c)).frame(width: 40, height: 40)
                                if c == selected {
                                    Circle().stroke(Color(hex: c), lineWidth: 3).frame(width: 50, height: 50)
                                    Image(systemName: "checkmark").font(.system(size: 15, weight: .heavy))
                                        .foregroundStyle(ProfileColor.isLight(ProfileColor.hex(c)) ? .black : .white)
                                }
                            }
                            .frame(width: 52, height: 52)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.vertical, 8)
                if selected != ProfileColor.lime {
                    Button("Вернуть лаймовый OXION") { selected = ProfileColor.lime; save(ProfileColor.lime) }
                }
            }
        }
        .navigationTitle("Цвет профиля")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            if let r: Resp = try? await API.call("/me/color") { selected = ProfileColor.value(r.color) }
            loaded = true
        }
    }

    private func save(_ c: UInt32) {
        guard loaded else { return }
        Task {
            let body: [String: Any] = c == ProfileColor.lime ? ["color": ""] : ["color": ProfileColor.hex(c)]
            do { let _: OK = try await API.call("/me/color", method: "POST", body: body) }
            catch { OxAlert.error(error.localizedDescription) }
        }
    }
}
