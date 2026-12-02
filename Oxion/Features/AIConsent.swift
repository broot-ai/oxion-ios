import SwiftUI

/// Согласие на передачу данных стороннему ИИ (App Review 5.1.2(i)).
/// Сервер не отправляет во внешнюю модель ничего, пока пользователь не разрешил; на ответ 428 приложение спрашивает здесь.
@MainActor
enum AIConsent {
    struct Info: Decodable { let given: Bool; let health: Bool; let provider: String?; let at: Double? }

    static var asking = false

    static func ask() async -> Bool {
        guard !asking else { return false }
        asking = true
        defer { asking = false }
        let info: Info? = try? await API.call("/ai/consent")
        if info?.given == true { return true }
        let provider = info?.provider ?? "внешний ИИ-провайдер"
        return await withCheckedContinuation { (c: CheckedContinuation<Bool, Never>) in
            var finished = false
            let finish: (Bool) -> Void = { v in if !finished { finished = true; c.resume(returning: v) } }
            OxAlert.show(icon: "sparkles", tint: Color(hex: 0x9B5CFF), title: "Разрешить ИИ-функции?",
                         message: "Чтобы ответить, OXION отправит ваш запрос (текст или фото) и нужные данные — имя, город, цель, уровень, недавние тренировки и вес — провайдеру ИИ: \(provider). Данные не продаются и не используются для рекламы. Данные «Здоровья» уходят, только если вы выберете второй вариант. Отозвать согласие — Профиль → Настройки → ИИ и данные.",
                         buttons: [
                            OxAlertButton(title: "Разрешить", role: .primary) { Task { finish(await give(health: false)) } },
                            OxAlertButton(title: "Разрешить вместе со «Здоровьем»", role: .normal) { Task { finish(await give(health: true)) } },
                            OxAlertButton(title: "Не сейчас", role: .normal) { finish(false) },
                         ])
        }
    }

    @discardableResult
    static func give(health: Bool) async -> Bool {
        do { let _: OK = try await API.call("/ai/consent", method: "POST", body: ["health": health]); return true }
        catch { OxAlert.error(error.localizedDescription); return false }
    }
}

/// Настройки: ИИ и данные — посмотреть, изменить и отозвать согласие
struct AIConsentSettingsView: View {
    @State private var info: AIConsent.Info?
    @State private var busy = false

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("ИИ и ваши данные", systemImage: "sparkles").font(.headline)
                    Text("ИИ-тренер, разбор еды по фото, подбор товаров и краткое содержание переписки работают через внешнего провайдера ИИ. Без вашего согласия OXION ничего ему не отправляет.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    if let p = info?.provider {
                        Text("Провайдер: \(p)").font(.footnote.weight(.semibold))
                    }
                }
                .padding(.vertical, 4)
            }
            Section {
                Toggle("Разрешить ИИ-функции", isOn: Binding(get: { info?.given ?? false }, set: { v in Task { await set(given: v, health: false) } }))
                Toggle("Передавать данные «Здоровья»", isOn: Binding(get: { info?.health ?? false }, set: { v in Task { await set(given: true, health: v) } }))
                    .disabled(info?.given != true)
            } footer: {
                Text("«Здоровье» — шаги, сон и пульс покоя: с ними советы точнее. Режим «ИИ на iPhone» работает на устройстве и согласия не требует.")
            }
            Section {
                NavigationLink { LegalDocView(doc: .privacy) } label: { Label("Политика конфиденциальности", systemImage: "hand.raised.fill") }
            }
        }
        .disabled(busy)
        .navigationTitle("ИИ и данные")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async { info = try? await API.call("/ai/consent") }

    private func set(given: Bool, health: Bool) async {
        busy = true
        defer { busy = false }
        if given {
            await AIConsent.give(health: health)
        } else {
            let _: OK? = try? await API.call("/ai/consent", method: "DELETE")
        }
        await load()
        Haptic.tap()
    }
}
