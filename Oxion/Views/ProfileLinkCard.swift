import SwiftUI

/// Карточка под сообщением со ссылкой ox-ion.ru/имя — как превью t.me в Telegram:
/// «OXION», имя, о себе, аватарка и кнопка «НАПИСАТЬ».
struct ProfileLinkCard: View {
    let username: String
    let mine: Bool

    struct Info: Decodable, Equatable {
        let id: Int
        let name: String?
        let username: String?
        let photo: String?
        let bio: String?
    }

    @MainActor private static var cache: [String: Info] = [:]
    @MainActor private static var missing: Set<String> = []
    private static let detector = try? NSDataDetector(types: NSTextCheckingResult.CheckingType.link.rawValue)

    /// первое имя из ссылок на профиль в тексте (ox-ion.ru/имя, …/@имя)
    static func username(in text: String) -> String? {
        guard !text.isEmpty, text.contains("/"), let det = detector else { return nil }
        let ns = text as NSString
        for m in det.matches(in: text, range: NSRange(location: 0, length: ns.length)) {
            guard let u = m.url, let r = ProfileLink.route(for: u), r.hasPrefix("u/") else { continue }
            let name = String(r.dropFirst(2))
            if !name.isEmpty { return name }
        }
        return nil
    }

    @Environment(AppModel.self) private var model
    @State private var info: Info?
    @State private var notFound = false
    @State private var busy = false

    private var accent: Color { mine ? Color.onLime : Color.limeInk }
    private var isMe: Bool { info?.id != nil && info?.id == model.me?.id }

    var body: some View {
        if notFound {
            EmptyView()
        } else {
            HStack(spacing: 0) {
                Rectangle().fill(accent).frame(width: 3)
                VStack(alignment: .leading, spacing: 0) {
                    Button { open() } label: { header }
                        .buttonStyle(.plain)
                    if let info, !isMe {
                        Rectangle().fill(accent.opacity(0.25)).frame(height: 0.5)
                            .padding(.top, 8)
                        Button { Task { await write(info) } } label: {
                            OxBusyLabel(busy: busy, tint: accent) {
                                Text("НАПИСАТЬ")
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(accent)
                            }
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 9)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .disabled(busy)
                    }
                }
                .padding(.leading, 9).padding(.trailing, 8).padding(.top, 7)
                .padding(.bottom, info != nil && !isMe ? 0 : 8)
            }
            .background(accent.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .frame(width: 236, alignment: .leading)
            .task(id: username) { await load() }
        }
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text("OXION").font(.subheadline.weight(.semibold)).foregroundStyle(accent)
                if let info {
                    Text(info.name ?? "@" + username).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Text(info.bio?.isEmpty == false ? info.bio! : "@" + (info.username ?? username))
                        .font(.subheadline).lineLimit(3).opacity(0.85)
                } else {
                    Text("@" + username).font(.subheadline.weight(.semibold)).lineLimit(1)
                    Bone(w: 120, h: 10).padding(.top, 4)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            avatar
        }
        .contentShape(Rectangle())
    }

    @ViewBuilder private var avatar: some View {
        if let p = API.media(info?.photo) {
            RemoteImage(url: p)
                .frame(width: 54, height: 54)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        } else if let info {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(accent.opacity(0.2))
                .frame(width: 54, height: 54)
                .overlay(Text(String((info.name ?? username).prefix(1)).uppercased()).font(.title3.bold()).foregroundStyle(accent))
        }
    }

    private func load() async {
        let key = username.lowercased()
        if let c = Self.cache[key] { info = c; return }
        if Self.missing.contains(key) { notFound = true; return }
        do {
            let r: Info = try await API.call("/usernames/resolve/" + username)
            Self.cache[key] = r
            withAnimation(.easeOut(duration: 0.2)) { info = r }
        } catch let e as APIError where e.status == 404 {
            Self.missing.insert(key); notFound = true
        } catch {}
    }

    private func open() {
        OxHaptics.play(.select)
        NotificationCenter.default.post(name: .oxionOpenRoute, object: "u/" + username)
    }

    private func write(_ info: Info) async {
        busy = true
        defer { busy = false }
        struct R: Decodable { let id: Int }
        do {
            let r: R = try await API.call("/chats/open", method: "POST", body: ["user_id": info.id])
            Haptic.success()
            model.chatOpen = AppModel.ChatOpen(chatId: r.id, msg: nil, summary: nil)
            model.selectedTab = .chats
        } catch { OxAlert.error(error.localizedDescription) }
    }
}
