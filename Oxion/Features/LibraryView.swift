import SwiftUI
import QuickLook
import QuickLookThumbnailing
import UniformTypeIdentifiers
import Photos

/// Хранилище OXION: всё, что пользователь сохранил через «Поделиться» или добавил сам.
/// Файлы лежат только на этом iPhone (в общей папке приложения), на сервер не отправляются.
struct LibraryView: View {
    enum Filter: String, CaseIterable, Identifiable {
        case all = "Все", photos = "Фото", videos = "Видео", docs = "Документы", links = "Ссылки", notes = "Заметки"
        var id: String { rawValue }
        func match(_ k: ShareInbox.Kind) -> Bool {
            switch self {
            case .all: return true
            case .photos: return k == .image
            case .videos: return k == .video
            case .docs: return k == .pdf || k == .document || k == .audio
            case .links: return k == .link
            case .notes: return k == .text
            }
        }
    }

    @State private var entries: [OxLibrary.Entry] = []
    @State private var filter: Filter = .all
    @State private var preview: URL?
    @State private var previewItems: [URL] = []
    @State private var note: OxLibrary.Entry?
    @State private var sendItems: [ChatSendItem]?
    @State private var importing = false
    @State private var selecting = false
    @State private var selected: Set<String> = []

    private var shown: [OxLibrary.Entry] { entries.filter { filter.match($0.kind) } }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Picker("Раздел", selection: $filter) {
                    ForEach(Filter.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)

                if shown.isEmpty {
                    ContentUnavailableView {
                        Label(entries.isEmpty ? "Хранилище пустое" : "Здесь пока пусто", systemImage: "tray")
                    } description: {
                        Text("В любом приложении нажмите «Поделиться» → OXION → «В хранилище OXION». Или добавьте файлы кнопкой «+».")
                    }
                    .padding(.top, 40)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 10)], spacing: 14) {
                        ForEach(shown) { e in tile(e) }
                    }
                }
                if !entries.isEmpty {
                    Text("\(entries.count) · \(ByteCountFormatter.string(fromByteCount: OxLibrary.totalBytes(), countStyle: .file)) на этом iPhone")
                        .font(.caption).foregroundStyle(Color.oxHint).frame(maxWidth: .infinity)
                }
            }
            .padding(16)
        }
        .background(Color.oxBg)
        .navigationTitle("Хранилище OXION")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { importing = true } label: { Image(systemName: "plus").accessibilityLabel("Добавить файлы") }
            }
            if !entries.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button(selecting ? "Готово" : "Выбрать") {
                        withAnimation(.snappy) { selecting.toggle(); selected = [] }
                    }
                }
            }
            if selecting && !selected.isEmpty {
                ToolbarItemGroup(placement: .bottomBar) {
                    Button { sendItems = entries.filter { selected.contains($0.id) }.map(ChatSendItem.init) } label: {
                        Label("В чат", systemImage: "paperplane")
                    }
                    Spacer()
                    Button(role: .destructive) {
                        OxAlert.confirm(icon: "trash.fill", title: "Удалить \(selected.count)?", message: "Файлы удалятся с этого iPhone.", action: "Удалить", destructive: true) {
                            for e in entries where selected.contains(e.id) { OxLibrary.delete(e) }
                            selected = []
                            selecting = false
                            reload()
                        }
                    } label: { Label("Удалить", systemImage: "trash") }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.item], allowsMultipleSelection: true) { r in
            guard case .success(let urls) = r else { return }
            importFiles(urls)
        }
        .quickLookPreview($preview, in: previewItems)
        .sheet(item: $note) { e in NoteSheet(entry: e) }
        .sheet(isPresented: Binding(get: { sendItems != nil }, set: { if !$0 { sendItems = nil } })) {
            if let items = sendItems { ChatSendSheet(items: items) { _ in } }
        }
        .onAppear(perform: reload)
        .refreshable { reload() }
    }

    private func reload() { entries = OxLibrary.list() }

    private func tile(_ e: OxLibrary.Entry) -> some View {
        let on = selected.contains(e.id)
        return Button { open(e) } label: {
            VStack(alignment: .leading, spacing: 6) {
                LibraryThumb(kind: e.kind, file: OxLibrary.fileURL(e), title: e.kind == .link ? (URL(string: e.url ?? "")?.host() ?? e.name) : e.name)
                    .aspectRatio(1, contentMode: .fit)
                    .overlay(alignment: .topTrailing) {
                        if selecting {
                            Image(systemName: on ? "checkmark.circle.fill" : "circle")
                                .font(.title3).foregroundStyle(on ? Color.onLime : .white, on ? Color.lime : .black.opacity(0.35))
                                .padding(6)
                        }
                    }
                Text(e.name).font(.caption.weight(.semibold)).lineLimit(1)
                Text(subtitle(e)).font(.caption2).foregroundStyle(Color.oxHint).lineLimit(1)
            }
        }
        .buttonStyle(.plain)
        .contextMenu { menu(e) }
        .accessibilityLabel("\(e.kind.title): \(e.name)")
    }

    private func subtitle(_ e: OxLibrary.Entry) -> String {
        var parts = [e.created.formatted(date: .abbreviated, time: .omitted)]
        if let s = e.size, s > 0 { parts.append(ByteCountFormatter.string(fromByteCount: s, countStyle: .file)) }
        return parts.joined(separator: " · ")
    }

    @ViewBuilder
    private func menu(_ e: OxLibrary.Entry) -> some View {
        Button { sendItems = [ChatSendItem(e)] } label: { Label("Отправить в чат", systemImage: "paperplane") }
        if let u = OxLibrary.fileURL(e) {
            ShareLink(item: u) { Label("Поделиться", systemImage: "square.and.arrow.up") }
        } else if let s = e.url, let u = URL(string: s) {
            ShareLink(item: u) { Label("Поделиться", systemImage: "square.and.arrow.up") }
        } else if let t = e.text {
            ShareLink(item: t) { Label("Поделиться", systemImage: "square.and.arrow.up") }
        }
        if e.kind == .image || e.kind == .video, let u = OxLibrary.fileURL(e) {
            Button { Task { await saveToPhotos(u, video: e.kind == .video) } } label: { Label("Сохранить в «Фото»", systemImage: "photo.badge.arrow.down") }
        }
        if e.kind == .image, let u = OxLibrary.fileURL(e) {
            Button {
                if let img = UIImage(contentsOfFile: u.path) { StoriesStore.shared.shareDraft = StoryPreset(media: .photo(img)) }
            } label: { Label("Сделать историю", systemImage: "circle.dashed.inset.filled") }
        }
        Divider()
        Button(role: .destructive) {
            OxLibrary.delete(e)
            withAnimation(.snappy) { reload() }
        } label: { Label("Удалить", systemImage: "trash") }
    }

    private func open(_ e: OxLibrary.Entry) {
        if selecting {
            if selected.contains(e.id) { selected.remove(e.id) } else { selected.insert(e.id) }
            Haptic.tap(.soft)
            return
        }
        switch e.kind {
        case .link:
            if let s = e.url, let u = URL(string: s) { OxBrowser.shared.open(u) }
        case .text:
            note = e
        default:
            guard let u = OxLibrary.fileURL(e) else { return }
            // листать можно все файлы текущего раздела
            previewItems = shown.compactMap { OxLibrary.fileURL($0) }
            preview = u
        }
    }

    private func importFiles(_ urls: [URL]) {
        var n = 0
        for u in urls.prefix(ShareInbox.maxItems) {
            let scoped = u.startAccessingSecurityScopedResource()
            defer { if scoped { u.stopAccessingSecurityScopedResource() } }
            // копия во временную папку, затем перенос в хранилище (оригинал в «Файлах» не трогаем)
            let tmp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + "-" + u.lastPathComponent)
            guard (try? FileManager.default.copyItem(at: u, to: tmp)) != nil else { continue }
            let type = UTType(filenameExtension: u.pathExtension) ?? .data
            if (try? OxLibrary.add(kind: ShareInbox.kind(for: type), moving: tmp, name: u.lastPathComponent, uti: type.identifier)) != nil { n += 1 }
        }
        reload()
        if n > 0 { Haptic.success() }
    }

    private func saveToPhotos(_ u: URL, video: Bool) async {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else {
            OxAlert.show(icon: "photo.badge.exclamationmark", title: "Нет доступа к «Фото»", message: "Разрешите OXION добавлять фото: Настройки → OXION → Фото.")
            return
        }
        do {
            try await PHPhotoLibrary.shared().performChanges {
                if video { PHAssetChangeRequest.creationRequestForAssetFromVideo(atFileURL: u) }
                else { PHAssetChangeRequest.creationRequestForAssetFromImage(atFileURL: u) }
            }
            Haptic.success()
            OxAlert.show(icon: "checkmark.circle.fill", title: "Сохранено в «Фото»")
        } catch { OxAlert.error(error.localizedDescription) }
    }
}

/// Превью элемента хранилища: картинка файла от системы или значок
struct LibraryThumb: View {
    let kind: ShareInbox.Kind
    let file: URL?
    let title: String
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 16, style: .continuous).fill(Color.oxCard)
            if let image {
                Image(uiImage: image).resizable().scaledToFill()
            } else {
                VStack(spacing: 6) {
                    Image(systemName: kind.symbol).font(.system(size: 26, weight: .medium)).foregroundStyle(Color.limeInk)
                    if kind == .link || kind == .text {
                        Text(title).font(.caption2).foregroundStyle(.secondary).lineLimit(2).multilineTextAlignment(.center).padding(.horizontal, 6)
                    }
                }
            }
            if kind == .video {
                Image(systemName: "play.fill").font(.caption).foregroundStyle(.white)
                    .frame(width: 30, height: 30).glassEffect(.regular, in: .circle)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
        .task(id: file) {
            guard let file else { return }
            let req = QLThumbnailGenerator.Request(fileAt: file, size: CGSize(width: 220, height: 220), scale: 2, representationTypes: .thumbnail)
            image = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: req).uiImage
        }
    }
}

/// Заметка или текст из хранилища
private struct NoteSheet: View {
    let entry: OxLibrary.Entry
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let c = entry.comment { Text(c).font(.subheadline).foregroundStyle(.secondary) }
                    Text(entry.text ?? "").textSelection(.enabled)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(18)
            }
            .navigationTitle(entry.name)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Закрыть") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button { UIPasteboard.general.string = entry.text; Haptic.success() } label: { Image(systemName: "doc.on.doc").accessibilityLabel("Скопировать") }
                }
            }
        }
    }
}
