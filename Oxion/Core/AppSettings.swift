import Foundation
import UIKit

/// Настройки, которые видны в приложении «Настройки» iPhone → Oxion (Settings.bundle).
enum AppSettings {
    /// Адреса сервера по порядку: основной домен, запасной, старый workers.dev.
    /// Если адрес не открывается (не дошёл DNS, провайдер режет), приложение само берёт следующий и запоминает его.
    // сеть приложения идёт через проверенный адрес; ссылки для людей — всегда ox-ion.ru (publicServer)
    static let servers = ["https://fit-app.brootai.workers.dev", "https://www.ox-ion.ru", "https://ox-ion.ru", "https://app.ox-ion.ru"]
    static var defaultServer: String { activeServer }
    /// адрес для ссылок, которые видят другие люди (поделиться, пригласить, @username) — всегда основной домен
    static let publicServer = "https://ox-ion.ru"
    static var publicURL: URL { URL(string: publicServer)! }
    static let legacyHosts: Set<String> = ["fit-app.brootai.workers.dev", "app.ox-ion.ru", "ox-ion.ru", "www.ox-ion.ru"]

    /// какой адрес сейчас работает (запоминается между запусками)
    static var activeServer: String {
        let d = UserDefaults.standard
        guard let s = d.string(forKey: "active_server"), servers.contains(s) else { return servers[0] }
        // запасной адрес держим не дольше 15 минут, потом снова пробуем основной
        if s != servers[0], Date().timeIntervalSince1970 - d.double(forKey: "active_server_at") > 900 {
            d.removeObject(forKey: "active_server"); return servers[0]
        }
        return s
    }

    /// адрес не открылся — переходим на следующий; true, если есть куда
    @discardableResult
    static func failover(from host: String?) -> Bool {
        guard let host, let i = servers.firstIndex(where: { URL(string: $0)?.host == host }), i + 1 < servers.count else { return false }
        UserDefaults.standard.set(servers[i + 1], forKey: "active_server")
        UserDefaults.standard.set(Date().timeIntervalSince1970, forKey: "active_server_at")
        return true
    }

    /// при запуске тихо проверяем основной адрес: если он уже работает — возвращаемся на него
    static func probePrimary() async {
        guard activeServer != servers[0], let u = URL(string: servers[0] + "/api/health") else { return }
        var r = URLRequest(url: u); r.timeoutInterval = 4
        if let (_, resp) = try? await URLSession.shared.data(for: r), (resp as? HTTPURLResponse).map({ $0.statusCode < 500 }) == true {
            UserDefaults.standard.removeObject(forKey: "active_server")
        }
    }
    /// ссылка ведёт на наш сервер (новый или старый адрес)
    static func isOurHost(_ h: String?) -> Bool {
        guard let h = h?.lowercased() else { return false }
        return legacyHosts.contains(h) || h == serverURL.host?.lowercased()
    }

    static func register() {
        // переезд на свой домен: сохранённый старый адрес меняем на новый
        if let s = UserDefaults.standard.string(forKey: "server_url"), s.contains("fit-app.brootai.workers.dev") {
            UserDefaults.standard.removeObject(forKey: "server_url")
        }
        Task.detached { await AppSettings.probePrimary() }
        UserDefaults.standard.register(defaults: [
            "haptics": true,
            "autoload_photos": true,
            "start_feed": "foryou",
            "shake_card": true,
            "shake_show": "card",
            "card_tilt": true,
            "pass_bright": true,
            "haptic_level": "normal",
            "sounds": true,
            "server_url": servers[0]
        ])
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        UserDefaults.standard.set("\(v) (\(b))", forKey: "app_version")
    }

    static var serverURL: URL {
        #if DEBUG
        // свой адрес из «Настроек» iPhone (для отладки); иначе — рабочий из списка
        let custom = UserDefaults.standard.string(forKey: "server_url") ?? ""
        var s = (custom.isEmpty || servers.contains(custom.trimmingCharacters(in: CharacterSet(charactersIn: "/ ")))) ? activeServer : custom
        #else
        // в релизе адрес сервера не меняется: иначе токен входа можно было бы «увести» на чужой сервер
        var s = defaultServer
        #endif
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.isEmpty { s = defaultServer }
        while s.hasSuffix("/") { s.removeLast() }
        if !s.hasPrefix("https://") && !s.hasPrefix("http://") { s = "https://" + s }
        return URL(string: s) ?? URL(string: defaultServer)!
    }

    static var haptics: Bool { UserDefaults.standard.bool(forKey: "haptics") }
    static var autoloadPhotos: Bool { UserDefaults.standard.bool(forKey: "autoload_photos") }
    static var shakeCard: Bool { UserDefaults.standard.bool(forKey: "shake_card") }
    static var startFeed: String { UserDefaults.standard.string(forKey: "start_feed") ?? "foryou" }
    static var version: String { UserDefaults.standard.string(forKey: "app_version") ?? "1.0" }
}

enum Haptic {
    static func tap(_ style: UIImpactFeedbackGenerator.FeedbackStyle = .light) {
        guard AppSettings.haptics, PowerSaver.allowsNow(.haptics) else { return }
        UIImpactFeedbackGenerator(style: style).impactOccurred()
    }
    static func success() {
        guard AppSettings.haptics, PowerSaver.allowsNow(.haptics) else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.success)
    }
    static func error() {
        guard AppSettings.haptics, PowerSaver.allowsNow(.haptics) else { return }
        UINotificationFeedbackGenerator().notificationOccurred(.error)
    }
}
