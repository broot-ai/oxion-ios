import SwiftUI
import Contacts
import CryptoKit

// MARK: - Найти друзей из контактов телефона
//
// Номера не уходят на сервер: телефон превращает каждый номер в SHA-256 (необратимый отпечаток),
// а сервер сравнивает отпечатки с номерами, привязанными в OXION. Находятся только те, кто
// не выключил «Находить меня по номеру».

struct ContactsSyncView: View {
    var onOpen: (ChatRef) -> Void = { _ in }

    struct Found: Decodable, Identifiable, Hashable {
        let id: Int
        let name: String
        let username: String?
        let photo: String?
        let lastSeen: Double?
        let hash: String
    }
    private struct Reply: Decodable { let items: [Found] }

    enum Phase: Equatable { case intro, denied, loading, done }

    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var phase: Phase = .intro
    @State private var found: [Found] = []
    @State private var names: [String: String] = [:]   // отпечаток → имя из контактов
    @State private var total = 0
    @State private var errorText: String?

    var body: some View {
        Group {
            switch phase {
            case .intro, .denied: intro
            case .loading:
                VStack(spacing: 14) {
                    ProgressView().controlSize(.large).tint(.lime)
                    Text("Ищем ваших знакомых в OXION…").font(.headline)
                    Text("Номера не покидают телефон — сравниваются только отпечатки").font(.footnote).foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            case .done: results
            }
        }
        .navigationTitle(phase == .done ? "Контакты в OXION" : "")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // доступ уже дали раньше — сразу ищем
            let st = CNContactStore.authorizationStatus(for: .contacts)
            if st == .authorized || st == .limited { await sync() }
            else if st == .denied || st == .restricted { phase = .denied }
        }
    }

    // MARK: вступление (как в TikTok: картинка, аватар, крупный заголовок, одна кнопка)

    private var intro: some View {
        VStack(spacing: 0) {
            ZStack(alignment: .bottom) {
                LinearGradient(colors: [Color.oxCard2, Color.oxBg], startPoint: .top, endPoint: .bottom)
                    .frame(height: 300)
                    .overlay {
                        VStack(spacing: 14) {
                            ForEach(0..<4, id: \.self) { i in
                                HStack(spacing: 12) {
                                    Circle().fill(Color.primary.opacity(0.08)).frame(width: 42, height: 42)
                                    VStack(alignment: .leading, spacing: 6) {
                                        Capsule().fill(Color.primary.opacity(0.08)).frame(width: [90, 120, 70, 110][i], height: 10)
                                        Capsule().fill(Color.primary.opacity(0.06)).frame(width: [170, 130, 190, 150][i], height: 10)
                                    }
                                    Spacer()
                                }
                            }
                        }
                        .padding(22)
                        .background(Color.oxBg.opacity(0.6), in: RoundedRectangle(cornerRadius: 28, style: .continuous))
                        .padding(.horizontal, 60)
                        .padding(.top, 40)
                        .mask(LinearGradient(colors: [.black, .black, .clear], startPoint: .top, endPoint: .bottom))
                    }
                Avatar(url: API.media(model.me?.photoUrl), name: model.me?.displayName ?? "", size: 104)
                    .padding(5)
                    .background(Color.oxBg, in: Circle())
                    .overlay(alignment: .bottomTrailing) {
                        FlameMark(size: 22)
                            .frame(width: 34, height: 34)
                            .background(Color.black, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .offset(x: 2, y: 2)
                    }
                    .offset(y: 56)
            }
            VStack(spacing: 12) {
                (Text("Разрешите OXION найти ваши ") + Text("контакты").foregroundStyle(Color.limeInk))
                    .font(.system(size: 30, weight: .heavy, design: .rounded))
                    .multilineTextAlignment(.center)
                Text(phase == .denied
                     ? "Доступ к контактам выключен. Включите его в настройках iPhone — и мы покажем, кто из знакомых уже в OXION."
                     : "Покажем, кто из ваших знакомых уже тренируется в OXION. Номера не отправляются на сервер — только их отпечатки.")
                    .font(.callout).foregroundStyle(.secondary).multilineTextAlignment(.center)
                if let errorText { Text(errorText).font(.footnote).foregroundStyle(.orange) }
            }
            .padding(.horizontal, 28)
            .padding(.top, 76)
            Spacer()
            Button {
                if phase == .denied {
                    if let u = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(u) }
                } else {
                    Task { await ask() }
                }
            } label: {
                Label(phase == .denied ? "Открыть настройки" : "Продолжить", systemImage: "person.crop.circle.badge.plus")
                    .font(.headline)
                    .frame(maxWidth: .infinity, minHeight: 54)
                    .contentShape(.capsule)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.lime)
            .foregroundStyle(Color.onLime)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .ignoresSafeArea(edges: .top)
    }

    // MARK: результат

    private var results: some View {
        List {
            if found.isEmpty {
                Section {
                    VStack(spacing: 10) {
                        Text("🤷").font(.system(size: 54))
                        Text("Пока никого из контактов нет в OXION").font(.headline)
                        Text("Проверили \(total) номеров. Пригласите друзей — тренироваться вместе веселее.")
                            .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                        ShareLink(item: URL(string: "https://fit-app.brootai.workers.dev/")!, message: Text("Тренируюсь в OXION — присоединяйся!")) {
                            Label("Пригласить друзей", systemImage: "square.and.arrow.up").font(.headline)
                        }
                        .buttonStyle(.glassProminent).tint(Color.lime).foregroundStyle(Color.onLime)
                        .padding(.top, 6)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                }
            } else {
                Section {
                    ForEach(found) { f in
                        HStack(spacing: 12) {
                            Avatar(url: API.media(f.photo), name: f.name, size: 44)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(names[f.hash] ?? f.name).font(.body.weight(.semibold)).lineLimit(1)
                                Text(names[f.hash] != nil && names[f.hash] != f.name ? "в OXION: \(f.name)" : (f.username.map { "@" + $0 } ?? PeerStatus.text(f.lastSeen)))
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            Button("Написать") {
                                Task {
                                    if let cid = await NewChatAPI.openUser(f.id) {
                                        Haptic.tap(.soft)
                                        onOpen(ChatRef(id: cid, name: f.name))
                                    }
                                }
                            }
                            .buttonStyle(.glassProminent).tint(Color.lime).foregroundStyle(Color.onLime)
                            .controlSize(.small)
                        }
                        .contentShape(Rectangle())
                    }
                } header: {
                    Text("Нашли \(found.count) из \(total) контактов")
                } footer: {
                    Text("Чтобы вас не находили по номеру, выключите это в «Настройки → Сообщения».")
                }
            }
        }
        .refreshable { await sync() }
    }

    // MARK: действия

    private func ask() async {
        do {
            let ok = try await CNContactStore().requestAccess(for: .contacts)
            if ok { await sync() } else { phase = .denied }
        } catch {
            phase = .denied
        }
    }

    private func sync() async {
        withAnimation { phase = .loading }
        // читаем номера в фоне — у некоторых тысячи контактов
        let book: [(String, String)] = await Task.detached(priority: .userInitiated) {
            var out: [(String, String)] = []
            let req = CNContactFetchRequest(keysToFetch: [CNContactGivenNameKey as CNKeyDescriptor, CNContactFamilyNameKey as CNKeyDescriptor,
                                                          CNContactPhoneNumbersKey as CNKeyDescriptor])
            try? CNContactStore().enumerateContacts(with: req) { c, _ in
                let name = [c.givenName, c.familyName].filter { !$0.isEmpty }.joined(separator: " ")
                for p in c.phoneNumbers {
                    if let n = ContactsSyncView.normalize(p.value.stringValue) { out.append((n, name)) }
                }
            }
            return out
        }.value
        var map: [String: String] = [:]
        for (n, name) in book { map[ContactsSyncView.hash(n)] = name }
        total = map.count
        names = map
        guard !map.isEmpty else { withAnimation { phase = .done }; return }
        do {
            let r: Reply = try await API.call("/contacts/sync", method: "POST", body: ["hashes": Array(map.keys.prefix(3000))])
            withAnimation(.snappy) { found = r.items; phase = .done }
            if !r.items.isEmpty { Haptic.success() }
        } catch {
            errorText = error.localizedDescription
            withAnimation { phase = .intro }
        }
    }

    /// Номер → только цифры с кодом страны (как на сервере): 8 900… и 900… → 7900…
    nonisolated static func normalize(_ raw: String) -> String? {
        var d = raw.filter(\.isNumber)
        if d.count == 11, d.hasPrefix("8") { d = "7" + d.dropFirst() }
        if d.count == 10, d.hasPrefix("9") { d = "7" + d }
        return (10...15).contains(d.count) ? d : nil
    }

    nonisolated static func hash(_ digits: String) -> String {
        SHA256.hash(data: Data(digits.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: - Пустой список чатов (как в Telegram)

struct EmptyChatsView: View {
    var onNew: () -> Void
    @State private var bounce = false

    var body: some View {
        VStack(spacing: 16) {
            Spacer(minLength: 120)
            Text("🐣")
                .font(.system(size: 120))
                .rotationEffect(.degrees(bounce ? -6 : 6), anchor: .bottom)
                .scaleEffect(bounce ? 1.04 : 0.97, anchor: .bottom)
                .animation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true), value: bounce)
                .accessibilityHidden(true)
            Text("Чатов пока нет.").font(.title3.weight(.semibold))
            Text("Найдите друзей по имени или из контактов телефона и начните переписку.")
                .font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
                .padding(.horizontal, 40)
            Spacer()
            Button(action: onNew) {
                Text("Новое сообщение")
                    .font(.headline)
                    .frame(maxWidth: 300, minHeight: 54)
                    .contentShape(.capsule)
            }
            .buttonStyle(.glassProminent)
            .tint(Color.lime)
            .foregroundStyle(Color.onLime)
            .padding(.bottom, 24)
        }
        .frame(maxWidth: .infinity)
        .onAppear { bounce = true }
    }
}
