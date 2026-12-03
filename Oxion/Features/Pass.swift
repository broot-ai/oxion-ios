import SwiftUI
import UIKit
import CryptoKit

// MARK: - Электронный пропуск OXION
//
// Как это работает:
// • сервер один раз выдаёт личный ключ пропуска (хранится в Связке ключей iOS);
// • телефон сам, без интернета, каждые 30 секунд считает новый QR: OXP1.<id>.<окно времени>.<подпись>;
// • администратор клуба сканирует QR — сервер проверяет подпись и время, отмечает вход
//   и гасит этот код, так что скриншот или пересланное фото второй раз не сработают.

enum PassCode {
    static let step: Double = 30

    static func isPass(_ s: String) -> Bool {
        s.trimmingCharacters(in: .whitespacesAndNewlines).hasPrefix("OXP1.")
    }

    /// QR для пропуска: подпись HMAC-SHA256 ключом пропуска (как на сервере)
    static func make(uid: Int, key: String, window: Int) -> String {
        let mac = HMAC<SHA256>.authenticationCode(for: Data("oxp:\(uid):\(window)".utf8), using: SymmetricKey(data: Data(key.utf8)))
        let sig = mac.map { String(format: "%02x", $0) }.joined().prefix(20)
        return "OXP1.\(String(uid, radix: 36)).\(String(window, radix: 36)).\(sig)"
    }
}

@MainActor
@Observable
final class PassStore {
    static let shared = PassStore()

    struct Club: Codable, Identifiable, Hashable {
        let id: Int
        let name: String
        let kindTitle: String?
        let role: String?
    }

    struct Info: Codable {
        let userId: Int
        let name: String
        let photo: String?
        let username: String?
        let since: Double?
        let premium: Bool
        let clubs: [Club]
    }

    private struct Reply: Decodable {
        let key: String
        let userId: Int
        let serverTime: Double
        let name: String
        let photo: String?
        let username: String?
        let since: Double?
        let premium: Bool?
        let clubs: [Club]?
    }

    private(set) var info: Info?
    private(set) var loading = false
    private(set) var error: String?
    /// разница часов «сервер − телефон», мс: если на телефоне неверное время, QR всё равно примут
    private var offset: Double = UserDefaults.standard.double(forKey: "oxion_pass_offset")

    private init() {
        if let d = UserDefaults.standard.data(forKey: "oxion_pass_info") {
            info = try? JSONDecoder().decode(Info.self, from: d)
        }
    }

    private static func keyName(_ uid: Int) -> String { "oxion_pass_key_\(uid)" }

    func hasKey(for uid: Int?) -> Bool {
        guard let uid, info?.userId == uid else { return false }
        return demoKey != nil || Keychain.get(Self.keyName(uid)) != nil
    }

    /// демо-режим для скриншотов: без сети (иначе ответ «не вошли» разлогинит симулятор)
    private var demo = false
    private var demoKey: String?

    func refresh() async {
        guard !loading, !demo else { return }
        loading = true
        defer { loading = false }
        do {
            let r: Reply = try await API.call("/pass")
            Keychain.set(Self.keyName(r.userId), r.key)
            offset = r.serverTime - Date().timeIntervalSince1970 * 1000
            UserDefaults.standard.set(offset, forKey: "oxion_pass_offset")
            let i = Info(userId: r.userId, name: r.name, photo: r.photo, username: r.username, since: r.since, premium: r.premium ?? false, clubs: r.clubs ?? [])
            info = i
            if let d = try? JSONEncoder().encode(i) { UserDefaults.standard.set(d, forKey: "oxion_pass_info") }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Текущее время сервера (по последней синхронизации)
    func serverNow(_ date: Date = Date()) -> Double { date.timeIntervalSince1970 + offset / 1000 }

    func code(for uid: Int?, at date: Date = Date()) -> String? {
        guard let uid, info?.userId == uid, let key = demoKey ?? Keychain.get(Self.keyName(uid)) else { return nil }
        let w = Int(floor(serverNow(date) / PassCode.step))
        return PassCode.make(uid: uid, key: key, window: w)
    }

    /// Сколько секунд осталось до следующего QR
    func secondsLeft(_ date: Date = Date()) -> Double {
        let t = serverNow(date)
        return PassCode.step - t.truncatingRemainder(dividingBy: PassCode.step)
    }

    /// Новый ключ: все старые QR (и скриншоты) сразу перестают работать
    func reset(uid: Int?) async throws {
        let _: OK = try await API.call("/pass/reset", method: "POST")
        if let uid { Keychain.set(Self.keyName(uid), nil) }
        await refresh()
    }

    #if DEBUG
    /// Только для скриншотов в симуляторе: пропуск с придуманными данными
    func demoFill() {
        demo = true
        demoKey = String(repeating: "ab", count: 32)   // в неподписанном симуляторе Связка ключей недоступна
        info = Info(userId: 42, name: "Алексей Смирнов", photo: nil, username: "alex.fit", since: 1_773_000_000_000, premium: true,
                    clubs: [Club(id: 1, name: "Iron Gym", kindTitle: "Зал", role: "member"), Club(id: 2, name: "Run Club Екб", kindTitle: "Клуб", role: "member")])
    }
    #endif

    func clear() {
        if let uid = info?.userId { Keychain.set(Self.keyName(uid), nil) }
        info = nil
        UserDefaults.standard.removeObject(forKey: "oxion_pass_info")
    }
}

// MARK: - Яркость экрана на время показа пропуска

@MainActor
enum PassBrightness {
    private static var saved: CGFloat?

    private static var screen: UIScreen? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return (scenes.first { $0.activationState == .foregroundActive } ?? scenes.first)?.screen
    }

    static func boost() {
        guard UserDefaults.standard.object(forKey: "pass_bright") as? Bool ?? true, let s = screen else { return }
        if saved == nil { saved = s.brightness }
        s.brightness = 1
    }

    static func restore() {
        guard let v = saved, let s = screen else { return }
        s.brightness = v
        saved = nil
    }
}

// MARK: - Наклон карточки вслед за телефоном + перелив (голограмма)

/// Наклон телефона: x — влево/вправо, y — к себе/от себя (примерно −1…1, от положения в момент открытия)
struct TiltCard<Content: View>: View {
    var enabled: Bool = true
    var maxAngle: Double = 16
    @ViewBuilder var content: (CGSize) -> Content

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage("card_tilt") private var tiltOn = true
    @State private var base: CGSize?
    @State private var running = false

    private var active: Bool { enabled && tiltOn && !reduceMotion && PowerSaver.allowsNow(.liveBackgrounds) }

    var body: some View {
        Group {
            if let t = TiltDemo.value {
                content(t)
                    .rotation3DEffect(.degrees(-t.height * maxAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                    .rotation3DEffect(.degrees(t.width * maxAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
            } else if active {
                TimelineView(.animation) { _ in
                    let t = current()
                    content(t)
                        .rotation3DEffect(.degrees(-t.height * maxAngle), axis: (x: 1, y: 0, z: 0), perspective: 0.55)
                        .rotation3DEffect(.degrees(t.width * maxAngle), axis: (x: 0, y: 1, z: 0), perspective: 0.55)
                }
            } else {
                content(.zero)
            }
        }
        .onAppear {
            guard active, !running else { return }
            running = true
            TiltMotion.shared.start()
            Task {
                try? await Task.sleep(for: .milliseconds(350))
                base = CGSize(width: TiltMotion.shared.x, height: TiltMotion.shared.y)
            }
        }
        .onDisappear {
            if running { TiltMotion.shared.stop(); running = false }
        }
    }

    private func current() -> CGSize {
        guard let base else { return .zero }
        let dx = (TiltMotion.shared.x - base.width) * 2.2
        let dy = (TiltMotion.shared.y - base.height) * 2.2
        return CGSize(width: max(-1, min(1, dx)), height: max(-1, min(1, dy)))
    }
}

/// Неподвижный наклон для скриншотов (в симуляторе нет датчиков)
enum TiltDemo { static var value: CGSize? }

/// Перелив: радужная полоса и блик, которые бегут по карточке при наклоне
struct HoloShine: View {
    var tilt: CGSize
    var dark: Bool = true

    var body: some View {
        let dx = tilt.width, dy = tilt.height
        ZStack {
            LinearGradient(
                colors: [Color(hex: 0xFF5ACD), Color(hex: 0xFFE45A), Color(hex: 0x7CFFB2), Color(hex: 0x5AD7FF),
                         Color(hex: 0x9B7BFF), Color(hex: 0xFF5ACD)],
                startPoint: UnitPoint(x: -0.4 + dx * 0.9, y: -0.2 + dy * 0.6),
                endPoint: UnitPoint(x: 1.4 + dx * 0.9, y: 1.2 + dy * 0.6))
                .opacity(dark ? 0.16 : 0.16)
                .blendMode(dark ? .plusLighter : .multiply)
                .mask {
                    // перелив идёт полосами, а не заливает всю карточку
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0.0), .init(color: .white, location: 0.3),
                        .init(color: .clear, location: 0.5), .init(color: .white, location: 0.72), .init(color: .clear, location: 1.0)
                    ], startPoint: UnitPoint(x: 0 + dx * 0.6, y: 0), endPoint: UnitPoint(x: 1 + dx * 0.6, y: 1))
                }
            // узкая блестящая полоса
            LinearGradient(stops: [
                .init(color: .clear, location: 0.0),
                .init(color: .white.opacity(dark ? 0.12 : 0.5), location: 0.48),
                .init(color: .clear, location: 0.62)
            ], startPoint: UnitPoint(x: 0 - dx * 0.8, y: 0 - dy * 0.5), endPoint: UnitPoint(x: 1 - dx * 0.8, y: 1 - dy * 0.5))
                .blendMode(.screen)
            // мягкий блик «от лампы»
            RadialGradient(colors: [.white.opacity(dark ? 0.14 : 0.45), .clear], center: UnitPoint(x: 0.5 - dx * 0.7, y: 0.35 - dy * 0.7),
                           startRadius: 2, endRadius: dark ? 200 : 260)
                .blendMode(.screen)
        }
        .compositingGroup()
        .allowsHitTesting(false)
    }
}

// MARK: - Карточка пропуска

struct PassCardView: View {
    @Environment(AppModel.self) private var model
    @State private var store = PassStore.shared

    private var uid: Int? { model.me?.id }

    var body: some View {
        TiltCard { t in
            TimelineView(.periodic(from: .now, by: 1)) { ctx in
                card(t, date: ctx.date)
            }
        }
        .task { await store.refresh() }
    }

    private func card(_ t: CGSize, date: Date) -> some View {
        VStack(spacing: 14) {
            header
            if let code = store.code(for: uid, at: date) {
                qr(code, date: date)
            } else if store.loading {
                ProgressView().tint(.lime).frame(width: 210, height: 250)
            } else {
                VStack(spacing: 10) {
                    Image(systemName: "wifi.exclamationmark").font(.largeTitle).foregroundStyle(Color.lime)
                    Text(store.error ?? "Пропуск ещё не выпущен")
                        .font(.footnote).multilineTextAlignment(.center).foregroundStyle(.white.opacity(0.8))
                    Button("Выпустить пропуск") { Task { await store.refresh() } }
                        .buttonStyle(.borderedProminent).tint(.lime).foregroundStyle(Color.onLime)
                }
                .frame(width: 210, height: 250)
            }
            footer
        }
        .padding(20)
        .frame(maxWidth: 330)
        .background {
            ZStack {
                Color(hex: 0x0B0C0E)
                LinearGradient(colors: [Color(hex: 0x1B1E22), Color(hex: 0x0B0C0E)], startPoint: .topLeading, endPoint: .bottomTrailing)
                RadialGradient(colors: [Color.lime.opacity(0.35), .clear], center: .topTrailing, startRadius: 4, endRadius: 260)
                HoloShine(tilt: t, dark: true)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 30, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .strokeBorder(LinearGradient(colors: [.white.opacity(0.45), .white.opacity(0.05), Color.lime.opacity(0.5)],
                                             startPoint: UnitPoint(x: 0 + t.width * 0.5, y: 0), endPoint: UnitPoint(x: 1, y: 1 + t.height * 0.5)),
                              lineWidth: 1.2)
        }
        .shadow(color: .black.opacity(0.35), radius: 28, x: -t.width * 14, y: 16 - t.height * 10)
        .environment(\.colorScheme, .dark)
    }

    private var header: some View {
        HStack(spacing: 12) {
            Avatar(url: API.media(store.info?.photo ?? model.me?.photoUrl), name: store.info?.name ?? model.me?.displayName ?? "", size: 46)
            VStack(alignment: .leading, spacing: 2) {
                Text(store.info?.name ?? model.me?.displayName ?? "OXION")
                    .font(.system(size: 18, weight: .heavy, design: .rounded)).foregroundStyle(.white)
                    .lineLimit(2).minimumScaleFactor(0.75)
                if let u = store.info?.username {
                    Text("@" + u).font(.caption.weight(.semibold)).foregroundStyle(.white.opacity(0.6))
                }
            }
            Spacer(minLength: 4)
            VStack(alignment: .trailing, spacing: 3) {
                Text("ПРОПУСК").font(.system(size: 10, weight: .black)).kerning(1.5).foregroundStyle(Color.lime)
                if store.info?.premium == true {
                    Text("PREMIUM").font(.system(size: 9, weight: .heavy)).kerning(1)
                        .foregroundStyle(Color.onLime).padding(.horizontal, 6).padding(.vertical, 2)
                        .background(Color.lime, in: Capsule())
                }
            }
        }
    }

    private func qr(_ code: String, date: Date) -> some View {
        let left = store.secondsLeft(date)
        return VStack(spacing: 10) {
            RoundQR(text: code, color: Color(hex: 0x0F1012))
                .frame(width: 190, height: 190)
                .padding(12)
                .background(.white, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .id(code)
                .transition(.blurReplace)
                .animation(.easeInOut(duration: 0.35), value: code)
                .accessibilityLabel("QR-код пропуска")
            HStack(spacing: 8) {
                ZStack {
                    Circle().stroke(.white.opacity(0.15), lineWidth: 3)
                    Circle().trim(from: 0, to: left / PassCode.step)
                        .stroke(Color.lime, style: StrokeStyle(lineWidth: 3, lineCap: .round))
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 1), value: left)
                }
                .frame(width: 16, height: 16)
                Text("Новый код через \(Int(left.rounded(.up))) с")
                    .font(.caption.weight(.semibold).monospacedDigit()).foregroundStyle(.white.opacity(0.75))
            }
        }
    }

    /// «марта 2026» — месяц в родительном падеже
    private static func sinceText(_ ms: Double) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ru_RU")
        f.dateFormat = "MMMM yyyy"
        return f.string(from: Date(timeIntervalSince1970: ms / 1000))
    }

    private var footer: some View {
        VStack(spacing: 8) {
            if let clubs = store.info?.clubs, !clubs.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(clubs.prefix(4)) { c in
                            Label(c.name, systemImage: "building.2.fill")
                                .font(.caption2.weight(.bold)).lineLimit(1)
                                .foregroundStyle(.white)
                                .padding(.horizontal, 9).padding(.vertical, 5)
                                .background(.white.opacity(0.1), in: Capsule())
                        }
                    }
                }
            } else {
                Text("Вступите в зал в разделе «Партнёры» — и пропуск откроет вход")
                    .font(.caption2).foregroundStyle(.white.opacity(0.55)).multilineTextAlignment(.center)
            }
            HStack {
                Text("ID \(String(format: "%06d", uid ?? 0))")
                Spacer()
                if let s = store.info?.since {
                    Text("в OXION с " + Self.sinceText(s))
                }
            }
            .font(.system(size: 10, weight: .semibold, design: .monospaced))
            .foregroundStyle(.white.opacity(0.45))
        }
    }
}

// MARK: - Проверка пропусков на входе (для админов и тренеров клуба)

struct PassGateItem: Identifiable {
    let id = UUID()
    var code: String?
    var clubId: Int?
}

struct PassVerify: Decodable {
    struct U: Decodable { let id: Int; let name: String; let photo: String? }
    struct C: Decodable { let id: Int; let name: String }
    struct M: Decodable { let role: String?; let joinedAt: Double? }
    let ok: Bool
    let reason: String?
    let message: String?
    let user: U?
    let club: C?
    let member: M?
    let checkedIn: Bool?
    let already: Bool?
    let lastAt: Double?
    let visitsMonth: Int?
    let canAdd: Bool?
}

struct PassGateView: View {
    var initialCode: String?
    var clubId: Int?
    var demo: PassVerify? = nil

    @Environment(\.dismiss) private var dismiss
    @AppStorage("pass_gate_club") private var savedClub = 0
    @State private var clubs: [PassStore.Club] = []
    @State private var selected: Int?
    @State private var result: PassVerify?
    @State private var lastCode: String?
    @State private var busy = false
    @State private var scanning = false
    @State private var errorText: String?
    @State private var started = false

    private struct ScannerReply: Decodable { let clubs: [PassStore.Club]; let admin: Bool? }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 18) {
                    if clubs.count > 1 {
                        Menu {
                            ForEach(clubs) { c in
                                Button { selected = c.id; savedClub = c.id } label: {
                                    if selected == c.id { Label(c.name, systemImage: "checkmark") } else { Text(c.name) }
                                }
                            }
                        } label: {
                            HStack {
                                Image(systemName: "building.2.fill")
                                Text(clubs.first { $0.id == selected }?.name ?? "Выберите клуб").bold()
                                Image(systemName: "chevron.up.chevron.down").font(.caption)
                            }
                            .padding(.horizontal, 16).padding(.vertical, 10)
                            .glassEffect(.regular.interactive(), in: .capsule)
                        }
                        .tint(.primary)
                    } else if let c = clubs.first {
                        Label(c.name, systemImage: "building.2.fill").font(.subheadline.bold()).foregroundStyle(.secondary)
                    }

                    if busy {
                        ProgressView().controlSize(.large).frame(height: 260)
                    } else if let r = result {
                        resultCard(r)
                    } else if let e = errorText {
                        resultShell(icon: "exclamationmark.triangle.fill", tint: .orange, title: "Не получилось проверить", text: e)
                    } else {
                        resultShell(icon: "qrcode.viewfinder", tint: .lime, title: "Проверка пропусков",
                                    text: "Наведите камеру на пропуск OXION в телефоне гостя. Код меняется каждые 30 секунд — скриншот не пройдёт.")
                    }

                    Button {
                        scanning = true
                    } label: {
                        Label(result == nil ? "Сканировать пропуск" : "Сканировать следующий", systemImage: "qrcode.viewfinder")
                            .font(.headline).frame(maxWidth: .infinity).padding(.vertical, 6)
                    }
                    .buttonStyle(.borderedProminent).tint(.lime).foregroundStyle(Color.onLime)
                    .controlSize(.large)
                }
                .padding(20)
            }
            .background(Color.oxBg.ignoresSafeArea())
            .navigationTitle("Вход в клуб")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { dismiss() } label: { Image(systemName: "xmark").accessibilityLabel("Закрыть") }
                }
            }
        }
        .fullScreenCover(isPresented: $scanning) {
            QRScanScreen { code in
                scanning = false
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    await verify(code)
                }
            }
        }
        .task {
            guard !started else { return }
            started = true
            if let demo { result = demo; lastCode = "demo"; clubs = [PassStore.Club(id: 1, name: "Iron Gym", kindTitle: "Зал", role: "admin")]; selected = 1; return }
            await loadClubs()
            if let c = initialCode { await verify(c) } else { scanning = true }
        }
    }

    // MARK: результат

    private func resultCard(_ r: PassVerify) -> some View {
        let good = r.ok
        let icon = good ? (r.already == true ? "checkmark.circle" : "checkmark.circle.fill") : (r.reason == "not_member" ? "person.crop.circle.badge.questionmark" : "xmark.octagon.fill")
        let tint: Color = good ? Color(hex: 0x34C759) : (r.reason == "not_member" ? .orange : Color(hex: 0xFF453A))
        let title: String = {
            if good && r.checkedIn == true { return "Вход отмечен" }
            if good && r.already == true { return "Уже отмечен сегодня" }
            if good { return "Пропуск действителен" }
            return r.reason == "not_member" ? "Не участник клуба" : "Пропуск не принят"
        }()
        return VStack(spacing: 14) {
            Image(systemName: icon)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(tint)
                .symbolEffect(.bounce, value: lastCode)
            Text(title).font(.title2.bold())
            if let u = r.user {
                HStack(spacing: 12) {
                    Avatar(url: API.media(u.photo), name: u.name, size: 54)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(u.name).font(.headline)
                        if let c = r.club { Text(c.name).font(.caption).foregroundStyle(.secondary) }
                        if let n = r.visitsMonth, r.member != nil {
                            Text("Визитов за 30 дней: \(n)").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Spacer()
                }
                .padding(14)
                .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            if let m = r.message, !(good && r.member != nil) {
                Text(m).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
            }
            if r.canAdd == true, let code = lastCode {
                Button {
                    Task { await verify(code, add: true) }
                } label: {
                    Label("Добавить в клуб и отметить вход", systemImage: "person.badge.plus").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered).controlSize(.large)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 22).padding(.horizontal, 16)
        .background(tint.opacity(0.1), in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 26, style: .continuous).strokeBorder(tint.opacity(0.35), lineWidth: 1))
    }

    private func resultShell(icon: String, tint: Color, title: String, text: String) -> some View {
        VStack(spacing: 12) {
            Image(systemName: icon).font(.system(size: 54, weight: .semibold)).foregroundStyle(tint)
            Text(title).font(.title3.bold())
            Text(text).font(.subheadline).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 28).padding(.horizontal, 16)
        .background(Color.oxCard2, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
    }

    // MARK: сеть

    private func loadClubs() async {
        guard let r: ScannerReply = try? await API.call("/pass/scanner") else { return }
        clubs = r.clubs
        if let id = clubId, clubs.contains(where: { $0.id == id }) { selected = id }
        else if clubs.contains(where: { $0.id == savedClub }) { selected = savedClub }
        else { selected = clubs.first?.id }
    }

    private func verify(_ code: String, add: Bool = false) async {
        let c = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard PassCode.isPass(c) else {
            result = nil
            errorText = "Это не пропуск OXION. Попросите гостя открыть пропуск: встряхнуть телефон в OXION → вкладка «Пропуск»."
            Haptic.error()
            return
        }
        busy = true
        defer { busy = false }
        var body: [String: Any] = ["code": c]
        if let s = selected { body["club_id"] = s }
        if add { body["add"] = true }
        do {
            let r: PassVerify = try await API.call("/pass/verify", method: "POST", body: body)
            errorText = nil
            lastCode = c
            withAnimation(.spring(duration: 0.4, bounce: 0.3)) { result = r }
            if r.ok { Haptic.success() } else { Haptic.error() }
        } catch {
            result = nil
            errorText = error.localizedDescription
            Haptic.error()
        }
    }
}

// MARK: - Настройки: визитка, пропуск, встряхивание

struct CardPassSettingsView: View {
    @Environment(AppModel.self) private var model
    @AppStorage("shake_card") private var shake = true
    @AppStorage("shake_show") private var shakeShow = "card"
    @AppStorage("card_tilt") private var tilt = true
    @AppStorage("pass_bright") private var bright = true
    @State private var confirmReset = false
    @State private var busy = false

    var body: some View {
        List {
            Section {
                OxSettingsHeader(icon: "wallet.pass.fill", tint: Color(hex: 0xB2EE37), title: "Визитка и пропуск",
                                 text: "Встряхните телефон в любом месте OXION — откроется визитка с QR или ваш пропуск в клуб.")
                    .oxHeaderRow()
            }
            Section {
                Toggle("Встряхнуть — открыть карточку", isOn: $shake)
                Picker("Что показывать", selection: $shakeShow) {
                    Text("Визитку").tag("card")
                    Text("Пропуск").tag("pass")
                    Text("Что открывали в прошлый раз").tag("last")
                }
                .disabled(!shake)
            } header: { Text("Встряхивание") } footer: {
                Text("Между визиткой и пропуском всегда можно переключиться вверху экрана.")
            }
            Section {
                Toggle("Наклон и перелив карточки", isOn: $tilt)
                Toggle("Максимальная яркость для пропуска", isOn: $bright)
            } header: { Text("Карточка") } footer: {
                Text("Карточка наклоняется вслед за телефоном и переливается. В режиме энергосбережения и при «Уменьшении движения» эффект выключается сам. Яркость нужна, чтобы сканер на ресепшене быстрее считал QR.")
            }
            Section {
                Button(role: .destructive) { confirmReset = true } label: {
                    HStack {
                        Label("Выпустить пропуск заново", systemImage: "arrow.triangle.2.circlepath")
                        if busy { Spacer(); ProgressView() }
                    }
                }
                .disabled(busy)
            } footer: {
                Text("Если кто-то получил доступ к вашему телефону или пропуску — выпустите новый. Старые QR сразу перестанут работать.")
            }
        }
        .navigationTitle("Визитка и пропуск")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog("Выпустить пропуск заново?", isPresented: $confirmReset, titleVisibility: .visible) {
            Button("Выпустить новый", role: .destructive) {
                busy = true
                Task {
                    defer { busy = false }
                    do {
                        try await PassStore.shared.reset(uid: model.me?.id)
                        Haptic.success()
                        OxAlert.show(icon: "checkmark.seal.fill", title: "Готово", message: "Новый пропуск выпущен, старые QR больше не действуют")
                    } catch { OxAlert.error(error.localizedDescription) }
                }
            }
        }
    }
}
