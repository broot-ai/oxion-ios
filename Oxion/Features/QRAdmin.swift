import SwiftUI
import Charts

/// Генератор динамических QR-кодов OXION (для администраторов платформы).
/// У каждого кода — свой идентификатор; назначение меняется без перепечатки. Статистика — без персональных данных.
struct QRAdminView: View {
    struct Item: Decodable, Identifiable {
        let code: String
        let kind: String
        let target: String?
        let title: String?
        let note: String?
        let campaign: String?
        let active: Bool
        let link: String
        let stats: [String: Int]?
        var id: String { code }
    }
    private struct ListResp: Decodable { let kinds: [String: String]; let demos: [String: String]; let items: [Item] }

    @State private var items: [Item] = []
    @State private var kinds: [String: String] = [:]
    @State private var demos: [String: String] = [:]
    @State private var creating = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                Button { creating = true } label: { Label("Новый QR-код", systemImage: "qrcode") }
            } footer: {
                Text("QR ведёт на …/q/<код>. Если OXION установлен — откроется приложение, если нет — App Clip (после публикации) или веб-карточка.")
            }
            if let error { Section { Text(error).foregroundStyle(.red) } }
            Section("Коды") {
                if items.isEmpty { Text("Пока нет QR-кодов").foregroundStyle(.secondary) }
                ForEach(items) { it in
                    NavigationLink { QRDetailView(code: it.code, kinds: kinds, demos: demos) } label: {
                        HStack(spacing: 12) {
                            RoundQR(text: it.link, color: .primary).frame(width: 44, height: 44).opacity(it.active ? 1 : 0.3)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(it.title ?? kinds[it.kind] ?? it.kind).font(.headline).lineLimit(1)
                                Text("\(kinds[it.kind] ?? it.kind)\(it.target.map { " · " + $0 } ?? "") · \(it.code)")
                                    .font(.caption).foregroundStyle(.secondary).lineLimit(1)
                            }
                            Spacer()
                            VStack(alignment: .trailing, spacing: 2) {
                                Text("\(it.stats?["scan"] ?? 0)").font(.headline.monospacedDigit())
                                Text("сканов").font(.caption2).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("QR-коды")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .refreshable { await load() }
        .sheet(isPresented: $creating) {
            QREditSheet(kinds: kinds, demos: demos, existing: nil) { await load() }
        }
    }

    private func load() async {
        do {
            let r: ListResp = try await API.call("/admin/qr")
            items = r.items; kinds = r.kinds; demos = r.demos; error = nil
        } catch { self.error = error.localizedDescription }
    }
}

/// Создание и смена назначения QR-кода
struct QREditSheet: View {
    let kinds: [String: String]
    let demos: [String: String]
    let existing: QRDetailView.Detail?
    var onDone: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var kind = "home"
    @State private var target = ""
    @State private var title = ""
    @State private var note = ""
    @State private var campaign = ""
    @State private var busy = false
    @State private var created: String?

    private let order = ["home", "workout", "exercise", "product", "food", "promo", "user", "club", "trainer"]

    var body: some View {
        NavigationStack {
            Form {
                Section("Куда ведёт") {
                    Picker("Назначение", selection: $kind) {
                        ForEach(order.filter { kinds[$0] != nil }, id: \.self) { Text(kinds[$0] ?? $0).tag($0) }
                    }
                    switch kind {
                    case "workout":
                        Picker("Тренировка", selection: $target) {
                            ForEach(demos.keys.sorted(), id: \.self) { Text(demos[$0] ?? $0).tag($0) }
                        }
                    case "exercise": TextField("ID упражнения из общего каталога", text: $target).keyboardType(.numberPad)
                    case "product": TextField("ID товара в магазине", text: $target).keyboardType(.numberPad)
                    case "user": TextField("@имя или ID пользователя", text: $target).textInputAutocapitalization(.never).autocorrectionDisabled()
                    case "club": TextField("Код клуба (как в ссылке /g/КОД)", text: $target).textInputAutocapitalization(.characters).autocorrectionDisabled()
                    case "trainer": TextField("ID тренера", text: $target).keyboardType(.numberPad)
                    default: EmptyView()
                    }
                }
                Section {
                    TextField("Название (видно в списке и на карточке)", text: $title)
                    TextField("Текст для рекламного материала", text: $note, axis: .vertical).lineLimit(2...5)
                    if existing == nil { TextField("Кампания (например, флаер-декабрь)", text: $campaign) }
                }
                if let created {
                    Section("Готово") {
                        RoundQR(text: created, color: .primary).frame(width: 180, height: 180).frame(maxWidth: .infinity)
                        Text(created).font(.footnote.monospaced()).textSelection(.enabled)
                    }
                }
            }
            .navigationTitle(existing == nil ? "Новый QR-код" : "Изменить назначение")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button(created == nil ? "Отмена" : "Закрыть") { dismiss() } }
                if created == nil {
                    ToolbarItem(placement: .confirmationAction) {
                        Button(existing == nil ? "Создать" : "Сохранить") { Task { await save() } }.disabled(busy)
                    }
                }
            }
            .onAppear {
                if let e = existing { kind = e.kind; target = e.target ?? ""; title = e.title ?? ""; note = e.note ?? "" }
                if kind == "workout", target.isEmpty { target = demos.keys.sorted().first ?? "start" }
            }
            .onChange(of: kind) { _, k in target = k == "workout" ? (demos.keys.sorted().first ?? "start") : "" }
        }
    }

    private struct Created: Decodable { let code: String; let link: String }

    private func save() async {
        busy = true
        defer { busy = false }
        let body: [String: Any] = ["kind": kind, "target": target, "title": title, "note": note, "campaign": campaign]
        do {
            if let e = existing {
                let _: OK = try await API.call("/admin/qr/\(e.code)", method: "PATCH", body: body)
                Haptic.success()
                await onDone()
                dismiss()
            } else {
                let r: Created = try await API.call("/admin/qr", method: "POST", body: body)
                Haptic.success()
                created = r.link
                await onDone()
            }
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

/// Карточка QR-кода: сам код, ссылка, статистика, журнал изменений
struct QRDetailView: View {
    let code: String
    let kinds: [String: String]
    let demos: [String: String]

    struct Detail: Decodable {
        struct Stats: Decodable { let total: [String: Int]; let days: [[String: AnyNum]] }
        struct Log: Decodable { let at: Double?; let name: String? }
        let code: String
        let kind: String
        let target: String?
        let title: String?
        let note: String?
        let active: Bool
        let link: String
        let stats: Stats
        let log: [Log]
    }
    /// число или строка (день) в статистике по дням
    enum AnyNum: Decodable {
        case n(Int), s(String)
        init(from d: Decoder) throws {
            let c = try d.singleValueContainer()
            if let i = try? c.decode(Int.self) { self = .n(i) } else { self = .s((try? c.decode(String.self)) ?? "") }
        }
        var int: Int { if case .n(let i) = self { return i } else { return 0 } }
        var str: String { if case .s(let s) = self { return s } else { return "" } }
    }

    @State private var d: Detail?
    @State private var editing = false
    @State private var image: UIImage?

    private let labels: [(String, String)] = [("scan", "Сканирований"), ("preview", "Открыто веб-карточек"), ("clip", "Запусков App Clip"),
                                              ("app", "Открыто в приложении"), ("to_app", "Переходов в приложение"), ("install", "Переходов в App Store")]

    var body: some View {
        List {
            if let d {
                Section {
                    VStack(spacing: 12) {
                        qrCard(d).frame(width: 240, height: 290)
                        Text(d.link).font(.footnote.monospaced()).textSelection(.enabled).multilineTextAlignment(.center)
                        HStack {
                            Button { UIPasteboard.general.string = d.link; Haptic.success() } label: { Label("Ссылка", systemImage: "doc.on.doc") }
                                .buttonStyle(.glass)
                            if let image {
                                ShareLink(item: Image(uiImage: image), preview: SharePreview("QR \(d.code)", image: Image(uiImage: image))) {
                                    Label("Картинка", systemImage: "square.and.arrow.up")
                                }
                                .buttonStyle(.glass)
                            }
                        }
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
                Section("Назначение") {
                    LabeledContent("Тип", value: kinds[d.kind] ?? d.kind)
                    if let t = d.target { LabeledContent("Цель", value: d.kind == "workout" ? (demos[t] ?? t) : t) }
                    if let t = d.title { LabeledContent("Название", value: t) }
                    Button("Изменить назначение") { editing = true }
                    Toggle("Код включён", isOn: Binding(get: { d.active }, set: { v in Task { await setActive(v) } }))
                }
                Section("За 30 дней") {
                    ForEach(labels, id: \.0) { k, t in LabeledContent(t, value: "\(d.stats.total[k] ?? 0)") }
                    if !d.stats.days.isEmpty {
                        Chart {
                            ForEach(Array(d.stats.days.enumerated()), id: \.offset) { _, day in
                                BarMark(x: .value("День", String((day["day"]?.str ?? "").suffix(5))), y: .value("Сканы", day["scan"]?.int ?? 0))
                                    .foregroundStyle(Color.lime)
                            }
                        }
                        .frame(height: 160)
                    }
                }
                if !d.log.isEmpty {
                    Section("Изменения") {
                        ForEach(Array(d.log.enumerated()), id: \.offset) { _, l in
                            HStack {
                                Text(l.name ?? "—")
                                Spacer()
                                if let at = l.at { Text(Date(timeIntervalSince1970: at / 1000), format: .dateTime.day().month().hour().minute()).foregroundStyle(.secondary) }
                            }
                            .font(.footnote)
                        }
                    }
                }
            } else {
                ProgressView().frame(maxWidth: .infinity)
            }
        }
        .navigationTitle(d?.title ?? "QR \(code)")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .sheet(isPresented: $editing) {
            QREditSheet(kinds: kinds, demos: demos, existing: d) { await load() }
        }
    }

    private func qrCard(_ d: Detail) -> some View {
        VStack(spacing: 10) {
            RoundQR(text: d.link, color: .black).frame(width: 200, height: 200)
            Text("OXION").font(.headline.weight(.heavy)).tracking(3).foregroundStyle(.black)
        }
        .padding(18)
        .background(.white, in: RoundedRectangle(cornerRadius: 28, style: .continuous))
    }

    private func load() async {
        d = try? await API.call("/admin/qr/\(code)")
        if let d {
            // картинка для печати: QR на белой карточке, 3×
            let r = ImageRenderer(content: qrCard(d).frame(width: 240, height: 290))
            r.scale = 3
            image = r.uiImage
        }
    }

    private func setActive(_ v: Bool) async {
        let _: OK? = try? await API.call("/admin/qr/\(code)", method: "PATCH", body: ["active": v])
        await load()
    }
}
