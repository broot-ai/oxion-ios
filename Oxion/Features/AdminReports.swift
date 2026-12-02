import SwiftUI

/// Модерация: жалобы на сообщения, истории, профили, отзывы и посты. Решение закрывает все жалобы на тот же объект.
struct AdminReportsView: View {
    struct Item: Decodable, Identifiable {
        let id: Int
        let kind: String
        let targetId: Int
        let targetUser: Int?
        let reason: String?
        let note: String?
        let status: String?
        let createdAt: Double?
        let fromName: String?
        let targetName: String?
        let preview: String?
        let media: String?
    }
    private struct Resp: Decodable { let items: [Item] }

    @State private var items: [Item] = []
    @State private var all = false
    @State private var error: String?

    private let kinds = ["message": "Сообщение", "story": "История", "user": "Профиль", "review": "Отзыв", "post": "Публикация"]
    private let reasons = ["spam": "Спам", "abuse": "Оскорбления", "nsfw": "Откровенное", "violence": "Насилие", "fraud": "Мошенничество", "other": "Другое"]

    var body: some View {
        List {
            Picker("", selection: $all) {
                Text("Новые").tag(false)
                Text("Все").tag(true)
            }
            .pickerStyle(.segmented)
            .listRowBackground(Color.clear)
            if items.isEmpty {
                ContentUnavailableView(error ?? "Жалоб нет", systemImage: "checkmark.shield")
            }
            ForEach(items) { x in
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("\(kinds[x.kind] ?? x.kind) · \(reasons[x.reason ?? ""] ?? "Другое")").font(.subheadline.bold())
                        Spacer()
                        if let t = x.createdAt {
                            Text(Date(timeIntervalSince1970: t / 1000), format: .relative(presentation: .named)).font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    Text("На: \(x.targetName ?? "—") (id \(x.targetUser.map(String.init) ?? "—")) · от: \(x.fromName ?? "—")")
                        .font(.caption).foregroundStyle(.secondary)
                    if let p = x.preview, !p.isEmpty { Text(p).font(.callout).lineLimit(6) }
                    if let m = x.media { RemoteImage(url: API.media(m), icon: "photo", fit: true).frame(maxHeight: 160).clipShape(RoundedRectangle(cornerRadius: 10)) }
                    if x.status == "new" {
                        HStack {
                            Button("Отклонить") { Task { await act(x, "dismiss") } }.buttonStyle(.glass)
                            Button("Удалить") { Task { await act(x, "remove") } }.buttonStyle(.glass).tint(.orange)
                            Button("Удалить и забанить") { Task { await act(x, "ban") } }.buttonStyle(.glassProminent).tint(.red)
                        }
                        .font(.caption.bold()).controlSize(.small)
                    } else {
                        Text("Решение: \(x.status ?? "")").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .navigationTitle("Жалобы")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: all) { await load() }
        .refreshable { await load() }
    }

    private func load() async {
        do { items = (try await API.call("/admin/reports", query: all ? ["status": "all"] : [:]) as Resp).items; error = nil }
        catch { self.error = error.localizedDescription }
    }

    private func act(_ x: Item, _ action: String) async {
        do {
            let _: OK = try await API.call("/admin/reports/\(x.id)", method: "POST", body: ["action": action])
            Haptic.success()
            await load()
        } catch { OxAlert.error(error.localizedDescription) }
    }
}
