import SwiftUI

/// Жалоба на любой пользовательский контент: сообщение, историю, профиль, отзыв (App Review 1.2).
/// Модераторы получают уведомление сразу и разбирают жалобу в течение 24 часов.
@MainActor
enum ReportFlow {
    enum Kind: String { case message, story, user, review, post }

    private static let reasons: [(String, String)] = [
        ("spam", "Спам или реклама"),
        ("abuse", "Оскорбления, угрозы, травля"),
        ("nsfw", "Откровенный контент"),
        ("violence", "Насилие или жестокость"),
        ("fraud", "Мошенничество"),
        ("other", "Другое"),
    ]

    /// - Parameters:
    ///   - id: id объекта (для отзыва — id тренера)
    ///   - userId: автор (для отзыва обязателен)
    static func present(_ kind: Kind, id: Int, userId: Int? = nil, name: String? = nil) {
        var buttons = reasons.map { key, title in
            OxAlertButton(title: title, role: .normal) { Task { await send(kind, id: id, userId: userId, reason: key, name: name) } }
        }
        buttons.append(OxAlertButton(title: "Отмена", role: .cancel))
        OxAlert.show(icon: "exclamationmark.bubble.fill", tint: Color(hex: 0xFF5A4E), title: "Пожаловаться",
                     message: "Что не так? Модераторы проверят жалобу в течение 24 часов.", buttons: buttons)
    }

    private struct Reply: Decodable { let ok: Bool?; let message: String? }

    private static func send(_ kind: Kind, id: Int, userId: Int?, reason: String, name: String?) async {
        var body: [String: Any] = ["kind": kind.rawValue, "id": id, "reason": reason]
        if let userId { body["user_id"] = userId }
        do {
            let r: Reply = try await API.call("/reports", method: "POST", body: body)
            Haptic.success()
            try? await Task.sleep(for: .milliseconds(350))
            OxAlert.show(icon: "checkmark.shield.fill", title: "Жалоба отправлена",
                         message: (r.message ?? "Модераторы проверят её в течение 24 часов.") + " Можно также заблокировать автора — он не сможет писать вам и видеть ваш контент.",
                         buttons: [
                            OxAlertButton(title: "Заблокировать\(name.map { " " + $0 } ?? "")", role: .destructive) { Task { await block(kind, id: id, userId: userId) } },
                            OxAlertButton(title: "Готово", role: .cancel),
                         ])
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private static func block(_ kind: Kind, id: Int, userId: Int?) async {
        let target = kind == .user ? id : userId
        guard let target else { return }
        do {
            let _: OK = try await API.call("/feed/users/\(target)/block", method: "POST")
            Haptic.success()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}
