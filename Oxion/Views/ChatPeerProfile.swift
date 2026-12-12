import SwiftUI

// MARK: - Профиль собеседника из чата (как в Telegram)
// Та же шапка, что и в своём профиле: аватарка по центру, при прокрутке «втекает» в Dynamic Island.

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
    /// «Мой профиль» из настроек: без кнопок звонка, с «Изм.», историями и балансом
    var isSelf = false

    /// свой профиль — тот же экран, что и профиль собеседника
    static func mine(_ me: Me) -> ChatPeerProfileView {
        ChatPeerProfileView(peer: Peer(id: me.id, name: me.displayName, photo: me.photoUrl, trainer: me.mode == "trainer",
                                       lastSeen: Date().timeIntervalSince1970 * 1000),
                            chatId: 0, messages: [], shielded: false, shieldLockedByPeer: false,
                            onCall: { _ in }, onToggleShield: {}, isSelf: true)
    }

    @Environment(AppModel.self) private var model
    @State private var stories = StoriesStore.shared
    @State private var editSheet = false
    @State private var showCard = false
    @State private var showCoins = false
    @State private var composeStory = false
    @State private var storyViewer: StoryViewerStart?

    @Environment(ChatsStore.self) private var chats
    @State private var user: FUser?
    @State private var posts: [FeedItem] = []
    @State private var tab = 0
    @State private var searching = false
    @State private var query = ""
    @State private var morph = OXIONProfileScrollController()
    @State private var collectible: CollectibleInfo?
    @State private var showCollectible = false

    private var chatItem: ChatItem? { chats.items.first { $0.id == chatId } }
    private var photos: [String] {
        isSelf ? posts.flatMap { $0.post.photos ?? [] }.reversed() : messages.compactMap { $0.deleted == true ? nil : $0.photo }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 0) {
                header
                if !isSelf { actions.padding(.top, 14) }
                info.padding(.top, isSelf ? 18 : 14)
                tabs.padding(.top, 18)
                tabContent.padding(.top, 10)
            }
            .padding(.bottom, 40)
        }
        .oxionMorphScroll(morph)
        .background(Color.oxBg)
        .oxProfileChrome()
        .toolbar(.hidden, for: .tabBar)
        .oxionIslandMorph(morph, url: API.media(peer.photo ?? user?.photo), name: peer.name ?? "", enabled: true)
        .sheet(isPresented: $showCollectible) { if let c = collectible { CollectibleSheet(info: c) } }
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text(isSelf ? (model.me?.displayName ?? "") : (peer.name ?? ""))
                    .font(.headline)
                    .opacity(morph.titleOpacity)
            }
            if isSelf {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    Button { composeStory = true } label: { Image(systemName: "plus.circle.dashed").accessibilityLabel("Новая история") }
                    Button("Изм.") { editSheet = true }.fontWeight(.semibold)
                }
            }
        }
        .sheet(isPresented: $editSheet) { NavigationStack { EditMyProfileView(asSheet: true) } }
        .fullScreenCover(isPresented: $showCard) { MyCardSheet() }
        .fullScreenCover(isPresented: $composeStory) { StoryComposer() }
        .fullScreenCover(item: $storyViewer) { StoryViewer(start: $0) }
        .navigationDestination(isPresented: $showCoins) { CoinsView() }
        .task { if isSelf && stories.me == nil { await stories.load() } }
        .task(id: user?.username) {
            if let un = user?.username { collectible = await CollectibleCheck.info(un) }
        }
        .sheet(isPresented: $searching) { searchSheet }
        .task { await load() }
    }

    // MARK: шапка

    private var header: some View {
        OXProfileHero(morph: morph, url: API.media(isSelf ? model.me?.photoUrl : (peer.photo ?? user?.photo)),
                      name: isSelf ? (model.me?.displayName ?? "") : (peer.name ?? "Пользователь"),
                      verified: peer.trainer == true || user?.trainer == true,
                      ring: myRing,
                      onAvatar: isSelf ? { openMyStories() } : nil) {
            VStack(spacing: 4) {
                HStack(spacing: 5) {
                    if PeerStatus.online(peer.lastSeen) { Circle().fill(Color.lime).frame(width: 7, height: 7) }
                    Text(PeerStatus.text(peer.lastSeen))
                        .foregroundStyle(PeerStatus.online(peer.lastSeen) ? Color.limeInk : Color.secondary)
                }
                if !isSelf, let un = user?.username {
                    Button {
                        if collectible != nil { showCollectible = true }
                        else { UIPasteboard.general.string = "@" + un; Haptic.success(); OxAlert.show(icon: "at", title: "Имя скопировано") }
                    } label: {
                        HStack(spacing: 4) {
                            Text("@" + un)
                            if collectible != nil { Image(systemName: "diamond.fill").font(.caption2) }
                        }
                        .foregroundStyle(Color.limeInk)
                    }
                    .buttonStyle(.plain)
                }
            }
        } chips: {
            if peer.trainer == true || user?.trainer == true {
                Label("Тренер", systemImage: "checkmark.seal.fill")
                    .font(.footnote.weight(.semibold))
                    .padding(.horizontal, 12).frame(height: 32)
                    .glassEffect(.regular.tint(Color.lime.opacity(0.35)), in: .capsule)
            }
            if isSelf { CoinBalanceChip { showCoins = true } }
        }
        .padding(.top, 6)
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
            Text(title).font(.caption2.weight(.medium))
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .glassEffect(.regular.interactive(), in: .rect(cornerRadius: 16))
    }

    // MARK: данные

    private var myRing: Bool? {
        guard isSelf, let g = stories.me, !g.stories.isEmpty else { return nil }
        return g.stories.contains { $0.seen != true }
    }

    private func openMyStories() {
        if let g = stories.me, !g.stories.isEmpty { storyViewer = StoryViewerStart(groups: [g], index: 0) }
        else { composeStory = true }
    }

    @ViewBuilder private var info: some View {
        if isSelf { selfInfo } else { peerInfo }
    }

    /// как в Telegram: имя пользователя с QR-кодом, «о себе», город
    private var selfInfo: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let un = model.me?.username, !un.isEmpty {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("имя пользователя").font(.caption).foregroundStyle(Color.oxHint)
                        Text("@" + un).font(.body).foregroundStyle(Color.limeInk)
                    }
                    Spacer()
                    Button { showCard = true } label: {
                        Image(systemName: "qrcode").font(.title3).foregroundStyle(Color.limeInk).frame(width: 44, height: 44)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("QR-код")
                }
                .padding(.horizontal, 16).padding(.vertical, 6)
                Divider().padding(.leading, 16)
            }
            if let b = model.me?.bio, !b.isEmpty {
                infoRow("о себе", b)
                Divider().padding(.leading, 16)
            }
            if let c = model.me?.city, !c.isEmpty { infoRow("город", c) }
            if (model.me?.bio ?? "").isEmpty && (model.me?.city ?? "").isEmpty && (model.me?.username ?? "").isEmpty {
                Button { editSheet = true } label: {
                    Text("Добавить имя пользователя и «О себе»").foregroundStyle(Color.limeInk)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(16)
                }
                .buttonStyle(.plain)
            }
        }
        .oxCardBG(20)
        .padding(.horizontal, 12)
    }

    private var peerInfo: some View {
        VStack(alignment: .leading, spacing: 0) {
            if peer.trainer == true || user?.trainer == true {
                infoRow("роль", "Тренер OXION", accent: true)
            }
            if let c = user?.city, !c.isEmpty { infoRow("город", c) }
            if let b = user?.bio, !b.isEmpty { infoRow("о себе", b) }
            if let u = user {
                infoRow("в OXION", "\(u.posts ?? 0) публикаций · \(u.followers ?? 0) подписчиков"
                        + ((u.monthWorkouts ?? 0) > 0 ? " · \(u.monthWorkouts!) тренировок за месяц" : ""))
            }
            if shielded {
                infoRow("переписка", shieldLockedByPeer ? "Собеседник включил защиту от снимков" : "Защищена от снимков экрана", accent: true)
            }
        }
        .oxCardBG(20)
        .padding(.horizontal, 12)
    }

    private func infoRow(_ label: String, _ value: String, accent: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label).font(.caption).foregroundStyle(Color.oxHint)
            Text(value).font(.body).foregroundStyle(accent ? Color.limeInk : .primary)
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
                        .foregroundStyle(tab == i ? Color.black : Color.primary)
                        .background(tab == i ? Color.lime : Color.primary.opacity(0.07), in: Capsule())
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
                Text("Публикаций пока нет").foregroundStyle(Color.oxHint).padding(.top, 30)
            } else {
                VStack(spacing: 10) {
                    ForEach(posts) { it in
                        NavigationLink { PostDetailView(postId: it.post.chainOf ?? it.post.id) } label: {
                            VStack(alignment: .leading, spacing: 8) {
                                if let t = it.post.text, !t.isEmpty {
                                    Text(t).font(.subheadline).foregroundStyle(.primary).multilineTextAlignment(.leading).lineLimit(5)
                                }
                                if let p = it.post.photos?.first, let u = API.media(p) {
                                    RemoteImage(url: u).frame(height: 180).frame(maxWidth: .infinity)
                                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                HStack(spacing: 14) {
                                    Label("\(it.post.likes ?? 0)", systemImage: "heart")
                                    Label("\(it.post.replies ?? 0)", systemImage: "bubble.right")
                                }
                                .font(.caption).foregroundStyle(Color.oxHint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(14)
                            .oxCardBG(18)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }
        } else {
            if photos.isEmpty {
                Text(isSelf ? "Фото из публикаций появятся здесь" : "Фото из переписки появятся здесь").foregroundStyle(Color.oxHint).padding(.top, 30)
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
