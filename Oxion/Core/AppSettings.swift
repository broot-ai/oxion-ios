import Foundation
import UIKit

/// Настройки, которые видны в приложении «Настройки» iPhone → Oxion (Settings.bundle).
enum AppSettings {
    /// свой домен; старый адрес на workers.dev продолжает работать — разосланные ссылки и QR не ломаются
    static let defaultServer = "https://app.ox-ion.ru"
    static let legacyHosts: Set<String> = ["fit-app.brootai.workers.dev", "app.ox-ion.ru"]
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
            "server_url": defaultServer
        ])
        let v = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0"
        let b = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        UserDefaults.standard.set("\(v) (\(b))", forKey: "app_version")
    }

    static var serverURL: URL {
        #if DEBUG
        var s = (UserDefaults.standard.string(forKey: "server_url") ?? defaultServer)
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
