import SwiftUI

// Политика конфиденциальности, Пользовательское соглашение и Правила сообщества.
// Актуальный текст с реквизитами оператора отдаёт сервер (/api/legal, он же — страницы /privacy и /terms
// для App Store Connect). В приложении зашит запасной вариант без сети (LegalBundled.swift).

enum LegalDoc: String, Identifiable, CaseIterable {
    case privacy, terms
    var id: String { rawValue }
    var title: String { self == .privacy ? "Политика конфиденциальности" : "Пользовательское соглашение" }
    var icon: String { self == .privacy ? "hand.raised.fill" : "doc.text.fill" }
}

struct LegalSection: Identifiable {
    let id = UUID()
    let title: String
    let icon: String
    let body: [String]
}

enum LegalText {}

/// Загружает актуальный текст документов с сервера (с кэшем на устройстве)
@MainActor
@Observable
final class LegalStore {
    static let shared = LegalStore()

    struct Payload: Codable {
        struct Sec: Codable { let title: String; let icon: String; let body: [String] }
        struct Sum: Codable { let icon: String; let title: String; let text: String }
        let edition: String
        let summary: [Sum]
        let privacy: [Sec]
        let terms: [Sec]
        let rules: [String]
    }

    private(set) var payload: Payload?
    private static let cacheKey = "legal_cache_v1"

    init() {
        if let d = UserDefaults.standard.data(forKey: Self.cacheKey) { payload = try? JSONDecoder().decode(Payload.self, from: d) }
    }

    func refresh() async {
        guard let p: Payload = try? await API.call("/legal") else { return }
        payload = p
        if let d = try? JSONEncoder().encode(p) { UserDefaults.standard.set(d, forKey: Self.cacheKey) }
    }

    var edition: String { payload?.edition ?? LegalText.bundledEdition }
    var summary: [(String, String, String)] { payload?.summary.map { ($0.icon, $0.title, $0.text) } ?? LegalText.bundledSummary }
    var rules: [String] { payload?.rules ?? LegalText.bundledRules }
    func sections(_ d: LegalDoc) -> [LegalSection] {
        if let p = payload { return (d == .privacy ? p.privacy : p.terms).map { LegalSection(title: $0.title, icon: $0.icon, body: $0.body) } }
        return d == .privacy ? LegalText.bundledPrivacy : LegalText.bundledTerms
    }
}

struct LegalDocView: View {
    let doc: LegalDoc
    @State private var store = LegalStore.shared

    var body: some View {
        let sections = store.sections(doc)
        ScrollViewReader { proxy in
            List {
                Section {
                    VStack(alignment: .leading, spacing: 10) {
                        Image(systemName: doc.icon)
                            .font(.system(size: 34, weight: .semibold))
                            .foregroundStyle(Color.onLime)
                            .frame(width: 64, height: 64)
                            .background(Color.lime, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                            .accessibilityHidden(true)
                        Text(doc.title).font(.largeTitle.bold())
                        Text(store.edition).font(.subheadline).foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 8)
                    .listRowBackground(Color.clear)
                }
                if doc == .privacy {
                    Section("Коротко") {
                        ForEach(store.summary, id: \.1) { icon, title, sub in
                            HStack(alignment: .top, spacing: 14) {
                                Image(systemName: icon).font(.title3).foregroundStyle(Color.limeInk).frame(width: 30).accessibilityHidden(true)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(title).font(.subheadline.bold())
                                    Text(sub).font(.footnote).foregroundStyle(.secondary)
                                }
                            }
                            .padding(.vertical, 2)
                        }
                    }
                }
                Section("Содержание") {
                    ForEach(sections) { s in
                        Button {
                            withAnimation { proxy.scrollTo(s.id, anchor: .top) }
                        } label: {
                            Label(s.title, systemImage: s.icon).foregroundStyle(.primary)
                        }
                    }
                }
                ForEach(sections) { s in
                    Section {
                        ForEach(Array(s.body.enumerated()), id: \.offset) { _, p in
                            Text(.init(p)).font(.callout).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                        }
                    } header: {
                        Label(s.title, systemImage: s.icon).font(.headline).foregroundStyle(.primary).textCase(nil)
                    }
                    .id(s.id)
                }
                Section {
                    ShareLink(item: sections.map { "\($0.title)\n" + $0.body.joined(separator: "\n") }.joined(separator: "\n\n"),
                              subject: Text(doc.title)) {
                        Label("Поделиться текстом", systemImage: "square.and.arrow.up")
                    }
                    if let u = URL(string: AppSettings.serverURL.absoluteString + (doc == .privacy ? "/privacy" : "/terms")) {
                        Link(destination: u) { Label("Открыть на сайте", systemImage: "safari") }
                    }
                }
            }
            .listStyle(.insetGrouped)
        }
        .navigationTitle(doc == .privacy ? "Конфиденциальность" : "Соглашение")
        .navigationBarTitleDisplayMode(.inline)
        .tint(Color.limeInk)
        .task { await store.refresh() }
    }
}

/// Строка «Продолжая, вы принимаете…» для экрана входа
struct LegalConsentLine: View {
    @State private var open: LegalDoc?
    var body: some View {
        VStack(spacing: 2) {
            Text("Продолжая, вы принимаете").foregroundStyle(.secondary)
            HStack(spacing: 4) {
                Button("Соглашение") { open = .terms }
                Text("и").foregroundStyle(.secondary)
                Button("Политику конфиденциальности") { open = .privacy }
            }
        }
        .font(.caption)
        .tint(Color.limeInk)
        .sheet(item: $open) { d in NavigationStack { LegalDocView(doc: d) } }
    }
}

/// Явное согласие с Правилами сообщества после входа (App Review 1.2: «нулевая терпимость»).
/// Показывается, пока пользователь не нажмёт «Принимаю»; согласие хранится на сервере.
struct CommunityRulesGate: View {
    var onAccept: () -> Void
    @State private var store = LegalStore.shared
    @State private var open: LegalDoc?
    @State private var busy = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    Image(systemName: "hand.raised.fill")
                        .font(.system(size: 34, weight: .semibold))
                        .foregroundStyle(Color.onLime)
                        .frame(width: 64, height: 64)
                        .background(Color.lime, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        .accessibilityHidden(true)
                    Text("Правила сообщества OXION").font(.largeTitle.bold())
                    Text("В OXION нулевая терпимость к недопустимому контенту и оскорбительным пользователям. Чтобы пользоваться лентой, чатами и историями, примите правила.")
                        .foregroundStyle(.secondary)
                    VStack(alignment: .leading, spacing: 12) {
                        ForEach(store.rules, id: \.self) { r in
                            Label { Text(r) } icon: { Image(systemName: "checkmark.shield.fill").foregroundStyle(Color.limeInk) }
                                .font(.callout)
                        }
                    }
                    .padding(16)
                    .background(Color.oxCard, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
                    HStack(spacing: 4) {
                        Button("Соглашение") { open = .terms }
                        Text("·").foregroundStyle(.secondary)
                        Button("Конфиденциальность") { open = .privacy }
                    }
                    .font(.footnote.weight(.semibold))
                    .tint(Color.limeInk)
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                Button {
                    Task {
                        busy = true
                        defer { busy = false }
                        do { let _: OK = try await API.call("/me/terms", method: "POST"); onAccept() }
                        catch { OxAlert.error(error.localizedDescription) }
                    }
                } label: {
                    HStack { if busy { ProgressView().tint(Color.onLime) }; Text("Принимаю правила").font(.headline) }
                        .frame(maxWidth: .infinity).padding(.vertical, 6)
                }
                .buttonStyle(.glassProminent).tint(Color.lime).foregroundStyle(Color.onLime)
                .controlSize(.large).disabled(busy)
                .padding(.horizontal, 20).padding(.bottom, 8)
            }
            .background(Color.oxBg)
        }
        .interactiveDismissDisabled()
        .sheet(item: $open) { d in NavigationStack { LegalDocView(doc: d) } }
        .task { await store.refresh() }
    }
}
