import SwiftUI

/// Подключение ИИ-ассистентов (Claude, ChatGPT, Cursor) к OXION по протоколу MCP.
/// Ассистент проходит вход OAuth: открывает страницу OXION, пользователь вводит одноразовый код отсюда.
struct McpSettingsView: View {
    private struct Conn: Decodable, Identifiable {
        let id: Int
        let name: String?
        let kind: String?
        let write: Bool?
        let createdAt: Double?
        let lastUsed: Double?
    }
    private struct ListResp: Decodable { let url: String?; let items: [Conn] }
    private struct CodeResp: Decodable { let code: String; let expiresIn: Int?; let url: String? }
    private struct KeyResp: Decodable { let key: String; let url: String? }

    @State private var items: [Conn] = []
    @State private var url = AppSettings.serverURL.absoluteString + "/mcp"
    @State private var code: String?
    @State private var codeUntil: Date?
    @State private var newKey: String?
    @State private var keyWrite = false
    @State private var loading = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Label("ИИ-ассистенты", systemImage: "sparkles").font(.headline)
                    Text("Подключите Claude, ChatGPT или Cursor — ассистент сможет смотреть ваши тренировки, статистику, цели и питание, а с разрешения — записывать тренировки, еду и вес. Переписки, ленту и платежи он не видит.")
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                .padding(.vertical, 4)
            }

            Section {
                copyRow(url)
            } header: { Text("Адрес сервера MCP") } footer: {
                Text("В Claude: Настройки → Коннекторы → Добавить свой коннектор → вставьте адрес. Откроется страница OXION — введите там код ниже.")
            }

            Section {
                if let code, let until = codeUntil, until > Date() {
                    VStack(spacing: 6) {
                        Text(code).font(.system(size: 34, weight: .bold, design: .monospaced)).tracking(4)
                            .frame(maxWidth: .infinity)
                        TimelineView(.periodic(from: .now, by: 1)) { ctx in
                            let left = max(0, Int(until.timeIntervalSince(ctx.date)))
                            Text("Действует ещё \(left / 60):\(String(format: "%02d", left % 60))").font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 6)
                    .contextMenu { Button("Скопировать", systemImage: "doc.on.doc") { UIPasteboard.general.string = code } }
                }
                Button {
                    Task { await getCode() }
                } label: {
                    Label(code == nil ? "Получить код подключения" : "Новый код", systemImage: "key.horizontal.fill")
                }
            } header: { Text("Код для входа") } footer: {
                Text("Код одноразовый и действует 10 минут. Никому его не пересылайте.")
            }

            Section {
                if items.isEmpty {
                    Text(loading ? "Загрузка…" : "Пока ничего не подключено").foregroundStyle(.secondary)
                }
                ForEach(items) { c in
                    HStack(spacing: 12) {
                        Image(systemName: c.kind == "key" ? "terminal.fill" : "sparkles")
                            .frame(width: 30, height: 30).background(Color.lime.opacity(0.18), in: RoundedRectangle(cornerRadius: 8))
                            .foregroundStyle(Color.limeInk)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(c.name ?? "Ассистент").font(.body.weight(.medium))
                            Text(subtitle(c)).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }
                    .swipeActions {
                        Button("Отключить", role: .destructive) { Task { await revoke(c) } }
                    }
                }
            } header: { Text("Подключено") } footer: {
                if !items.isEmpty { Text("Смахните влево, чтобы отключить ассистента.") }
            }

            Section {
                if let newKey {
                    copyRow(newKey)
                    Text("Сохраните ключ сейчас — больше он не покажется. Он работает как пароль.").font(.footnote).foregroundStyle(.orange)
                }
                Toggle("Разрешить запись", isOn: $keyWrite)
                Button { Task { await makeKey() } } label: { Label("Создать ключ", systemImage: "plus.circle.fill") }
            } header: { Text("Ключ для Claude Code и Cursor") } footer: {
                Text("Для программ, где можно указать заголовок: Authorization: Bearer <ключ>. Например: claude mcp add --transport http oxion \(url) --header \"Authorization: Bearer <ключ>\"")
            }
        }
        .navigationTitle("ИИ-ассистенты (MCP)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
    }

    private func copyRow(_ s: String) -> some View {
        Button {
            UIPasteboard.general.string = s
            Haptic.success()
        } label: {
            HStack {
                Text(s).font(.footnote.monospaced()).lineLimit(2).foregroundStyle(.primary)
                Spacer()
                Image(systemName: "doc.on.doc").foregroundStyle(Color.limeInk)
            }
        }
    }

    private func subtitle(_ c: Conn) -> String {
        var s = (c.write ?? false) ? "Чтение и запись" : "Только чтение"
        if let t = c.lastUsed, t > 0 {
            let f = RelativeDateTimeFormatter(); f.locale = Locale(identifier: "ru_RU")
            s += " · был " + f.localizedString(for: Date(timeIntervalSince1970: t / 1000), relativeTo: Date())
        }
        return s
    }

    private func load() async {
        loading = true
        defer { loading = false }
        if let r: ListResp = try? await API.call("/me/mcp") {
            items = r.items
            if let u = r.url { url = u }
        }
    }

    private func getCode() async {
        do {
            let r: CodeResp = try await API.call("/me/mcp/code", method: "POST")
            code = r.code
            codeUntil = Date().addingTimeInterval(TimeInterval(r.expiresIn ?? 600))
            UIPasteboard.general.string = r.code
            Haptic.success()
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func makeKey() async {
        do {
            let r: KeyResp = try await API.call("/me/mcp/key", method: "POST", body: ["name": "Личный ключ", "write": keyWrite])
            newKey = r.key
            Haptic.success()
            await load()
        } catch { OxAlert.error(error.localizedDescription) }
    }

    private func revoke(_ c: Conn) async {
        do {
            let _: OK = try await API.call("/me/mcp/\(c.id)", method: "DELETE")
            items.removeAll { $0.id == c.id }
            Haptic.success()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}
