import SwiftUI

/// Единые QR-коды OXION в полном приложении: …/q/<код> и oxion://q/<код>.
/// Назначение спрашиваем у сервера — его можно поменять без перепечатки QR.
@MainActor
enum QRRoutes {
    nonisolated static func isCode(_ s: String) -> Bool {
        (6...16).contains(s.count) && s.allSatisfy { "0123456789abcdefghjkmnpqrstvwxyz".contains($0) }
    }

    private struct Resolved: Decodable {
        struct Item: Decodable { let id: Int; let muscle: String? }
        struct DataBox: Decodable { let key: String?; let title: String?; let items: [Item]? }
        let kind: String
        let title: String?
        let note: String?
        let route: String?
        let data: DataBox?
    }

    static func open(_ code: String, model: AppModel) {
        guard isCode(code) else { return }
        Task {
            do {
                let r: Resolved = try await API.call("/qr/\(code)", query: ["client": "app"])
                if r.kind == "workout", let items = r.data?.items, !items.isEmpty {
                    let title = r.data?.title ?? "Тренировка"
                    OxAlert.confirm(icon: "dumbbell.fill", title: title,
                                    message: "Добавить эту тренировку в дневник на сегодня? Упражнений: \(items.count).", action: "Добавить") {
                        Task { await addWorkout(title: title, items: items, model: model) }
                    }
                } else if r.kind == "promo" {
                    if let t = r.title, !t.isEmpty { OxAlert.show(icon: "megaphone.fill", title: t, message: r.note ?? "") }
                    model.handle(route: r.route ?? "diary")
                } else if let route = r.route, !route.hasPrefix("qr/") {
                    model.handle(route: route)
                }
            } catch {
                OxAlert.show(icon: "qrcode.viewfinder", tint: .orange, title: "QR-код не открылся", message: error.localizedDescription)
            }
        }
    }

    /// Демо-тренировка из QR → тренировка в дневнике на сегодня с этими упражнениями
    private static func addWorkout(title: String, items: [Resolved.Item], model: AppModel) async {
        do {
            let groups = Array(Set(items.compactMap(\.muscle)))
            var w: WorkoutFull = try await API.call("/workouts", method: "POST",
                                                    body: ["date": RU.dayFormatter.string(from: Date()), "title": title, "groups": groups])
            for it in items {
                w = try await API.call("/workouts/\(w.id)/exercises", method: "POST", body: ["exercise_id": it.id])
            }
            Haptic.success()
            model.workoutBox = AppModel.IdBox(id: w.id)
        } catch {
            OxAlert.error(error.localizedDescription)
        }
    }

    /// Ссылка, которую пользователь открыл в App Clip до установки OXION (файл в общей группе приложений)
    static func takeClipHandoff() -> String? {
        guard let dir = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: "group.ru.oxion.app") else { return nil }
        let f = dir.appendingPathComponent("clip_handoff.json")
        guard let d = try? Data(contentsOf: f) else { return nil }
        try? FileManager.default.removeItem(at: f)
        guard let o = try? JSONSerialization.jsonObject(with: d) as? [String: Any], let s = o["link"] as? String, let u = URL(string: s),
              let at = o["at"] as? Double, Date().timeIntervalSince1970 - at < 7 * 86400 else { return nil }
        if let r = ProfileLink.route(for: u) { return r }
        // старые ссылки App Clip: /clip/exercise/12, /clip/trainer/34
        let p = u.pathComponents.filter { $0 != "/" }
        if let i = p.firstIndex(of: "clip"), p.count > i + 2 {
            switch p[i + 1] {
            case "exercise": return "exercise/" + p[i + 2]
            case "trainer": return "trainer/" + p[i + 2]
            default: return nil
            }
        }
        return nil
    }
}
