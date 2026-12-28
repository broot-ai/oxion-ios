import SwiftUI
import MultipeerConnectivity
import NearbyInteraction

// OXION Drop: поднесите телефоны друг к другу на экране «Моя визитка» —
// у острова появится предложение отправить визитку. После отправки создаётся
// переписка, первым сообщением в ней — карточка-визитка.
// Поиск — по Bluetooth/Wi‑Fi (MultipeerConnectivity), расстояние — по UWB (NearbyInteraction).
// На сервер уходит только сама визитка и только после нажатия «Отправить».

/// Карточка-визитка в чате
struct ContactCardBody: View {
    let card: JSONValue?
    let fg: Color
    let sub: Color

    var body: some View {
        let name = card?["name"]?.string ?? "Профиль"
        let uid = card?["uid"]?.int ?? 0
        let tags = (card?["tags"]?.array ?? []).compactMap(\.string)
        NavigationLink { UserProfileView(userId: uid) } label: {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 12) {
                    Avatar(url: API.media(card?["photo"]?.string), name: name, size: 50)
                        .overlay(Circle().stroke(Color.lime.opacity(0.6), lineWidth: 2))
                    VStack(alignment: .leading, spacing: 2) {
                        Text(name).font(.headline).foregroundStyle(fg).lineLimit(1)
                        if let u = card?["username"]?.string {
                            Text("@" + u).font(.subheadline.weight(.semibold)).foregroundStyle(Color.limeInk)
                        }
                    }
                }
                if !tags.isEmpty {
                    HStack(spacing: 6) {
                        ForEach(tags, id: \.self) { t in
                            Text(t).font(.caption).padding(.horizontal, 8).padding(.vertical, 4)
                                .background(Color.lime.opacity(0.16), in: Capsule())
                                .foregroundStyle(fg)
                        }
                    }
                }
                HStack {
                    Text(card?["link"]?.string?.replacingOccurrences(of: "https://", with: "") ?? "")
                        .font(.caption.monospaced()).foregroundStyle(sub).lineLimit(1)
                    Spacer()
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(sub)
                }
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Визитка \(name). Открыть профиль")
    }
}

private struct SentRes: Decodable { let id: Int }

/// Всплывашка у острова поверх экрана визитки
struct OxDropOverlay: View {
    @Environment(AppModel.self) private var model
    @State private var m = NearbyManager()
    @State private var target: NearbyPeer?
    @State private var dismissed: Set<Int> = []
    @State private var stage: Stage = .idle
    @State private var chat: ChatRef?
    @State private var lastNearHaptic = Date.distantPast
    var onOpenChat: (ChatRef) -> Void

    enum Stage: Equatable { case idle, offer, sending, sent }

    /// «вплотную»: ближе 15 см; без UWB — сразу, как только нашли друг друга
    private func close(_ p: NearbyPeer) -> Bool {
        guard p.userId != nil else { return false }
        if NearbyManager.uwbSupported, let d = p.distance { return d < 0.15 }
        return !NearbyManager.uwbSupported
    }

    var body: some View {
        VStack {
            if stage != .idle, let p = target {
                card(p)
                    .transition(.asymmetric(
                        insertion: .scale(scale: 0.3, anchor: .top).combined(with: .opacity),
                        removal: .scale(scale: 0.3, anchor: .top).combined(with: .opacity)))
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.top, 4)
        .animation(.spring(duration: 0.5, bounce: 0.3), value: stage)
        .onAppear {
            let me = model.me
            m.start(uid: me?.id ?? 0, name: me?.displayName ?? "OXION", photo: me?.photoUrl)
        }
        .onDisappear { m.stop() }
        .onChange(of: m.peers) { _, ps in
            guard stage == .idle, let p = ps.first(where: { close($0) && !dismissed.contains($0.userId ?? 0) }) else { return }
            target = p
            OxHaptics.play(.select)
            Haptic.success()
            stage = .offer
        }
    }

    @ViewBuilder
    private func card(_ p: NearbyPeer) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                if stage == .sent {
                    Image(systemName: "checkmark").font(.title2.weight(.heavy)).foregroundStyle(Color.onLime)
                        .frame(width: 40, height: 40).background(Color.lime, in: Circle())
                        .frame(width: 54, height: 54).background(Color.lime.opacity(0.15), in: Circle())
                } else {
                    Image("ox-logo").resizable().scaledToFit().frame(width: 54, height: 54)
                        .shadow(color: Color.lime.opacity(0.5), radius: 8)
                }
                VStack(alignment: .leading, spacing: 2) {
                    (Text("Визитка ") + Text(stage == .sent ? "отправлена" : "OXION").foregroundColor(Color.lime))
                        .font(.title3.weight(.semibold))
                    Text(stage == .sent ? "\(p.name) получит её в чате" : "Рядом: \(p.name)")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.55)).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            if stage == .sent {
                Button {
                    if let chat { onOpenChat(chat) }
                    stage = .idle
                } label: {
                    Text("Написать").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Color.onLime).background(Color.lime, in: Capsule())
                }
            } else {
                HStack(spacing: 12) {
                    Button {
                        dismissed.insert(p.userId ?? 0)
                        stage = .idle
                    } label: {
                        Text("Отмена").font(.headline).frame(maxWidth: .infinity, minHeight: 48)
                            .foregroundStyle(Color(hex: 0xD0213A))
                            .background(LinearGradient(colors: [Color(hex: 0xB9BBB8), Color(hex: 0x8F918E)], startPoint: .top, endPoint: .bottom), in: Capsule())
                    }
                    Button { Task { await send(p) } } label: {
                        ZStack {
                            if stage == .sending { ProgressView().tint(Color.onLime) } else { Text("Отправить").font(.headline) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .foregroundStyle(Color.onLime).background(Color.lime, in: Capsule())
                    }
                    .disabled(stage == .sending)
                }
            }
        }
        .foregroundStyle(.white)
        .padding(20)
        .background(Color.black, in: RoundedRectangle(cornerRadius: 44, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 20, y: 8)
        .environment(\.colorScheme, .dark)
    }

    private func send(_ p: NearbyPeer) async {
        guard let uid = p.userId else { return }
        stage = .sending
        do {
            let r: IdResponse = try await API.call("/chats/open", method: "POST", body: ["user_id": uid])
            let _: SentRes = try await API.call("/chats/\(r.id)/messages", method: "POST", body: ["kind": "contact"])
            chat = ChatRef(id: r.id, name: p.name)
            dismissed.insert(uid)
            OxHaptics.play(.setDone)
            stage = .sent
        } catch {
            stage = .offer
            OxAlert.error(error.localizedDescription)
        }
    }
}
